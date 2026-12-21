// Runs one of the web player scripts (lib/app/utils/web_player_scripts.dart)
// against a stand-in page and prints what the page saw, as JSON.
//
//   node web_player_harness.js <script.js> <scenario>
//
// The stand-ins model the parts of JW Player 8 and HTMLVideoElement the
// scripts touch, including the case behind the fullscreen handover bug: a
// JW player that is set up but never autostarts (on a phone JW only
// autostarts once it is reported viewable).
'use strict';
const fs = require('fs');
const vm = require('vm');

const [scriptPath, scenario] = process.argv.slice(2);
const script = fs.readFileSync(scriptPath, 'utf8');

const log = [];

function makeVideo({ readyState = 0, metadataAfter = null, audioTracks = null } = {}) {
  const listeners = {};
  const v = {
    readyState,
    currentTime: 0,
    paused: true,
    src: 'blob:stream',
    currentSrc: 'blob:stream',
    audioTracks,
    addEventListener(type, fn) { (listeners[type] = listeners[type] || []).push(fn); },
    play() { v.paused = false; log.push(['video.play', v.currentTime]); return Promise.resolve(); },
    fire(type) { (listeners[type] || []).forEach((f) => f({})); },
  };
  if (metadataAfter != null) {
    setTimeout(() => { v.readyState = 1; v.fire('loadedmetadata'); }, metadataAfter);
  }
  return v;
}

function makeJw({ setUpAfter = 0, state = 'idle', tracks = null, current = 0 } = {}) {
  const handlers = {};
  let setUp = setUpAfter === 0;
  const p = {
    state, position: 0, current, tracks,
    getState() { return p.state; },
    play() { log.push(['jw.play', p.position]); p.state = 'playing'; },
    seek(s) { log.push(['jw.seek', s]); p.position = s; if (p.state === 'idle') p.state = 'playing'; },
    on(type, fn) { (handlers[type] = handlers[type] || []).push(fn); return p; },
    fire(type, e) { (handlers[type] || []).forEach((f) => f(e)); },
    getAudioTracks() { return p.tracks || []; },
    getCurrentAudioTrack() { return p.current; },
    setCurrentAudioTrack(i) {
      log.push(['jw.setCurrentAudioTrack', i]);
      p.current = i;
      // JW answers asynchronously with the change.
      setTimeout(() => p.fire('audioTrackChanged', { currentTrack: i, tracks: p.tracks }), 10);
    },
  };
  // Before setup jwplayer() hands back an object without a playlist.
  p.getPlaylistItem = () => (setUp ? { file: 'master.m3u8' } : undefined);
  if (!setUp) setTimeout(() => { setUp = true; }, setUpAfter);
  return p;
}

const handlerCalls = [];
function makeWindow({ jw = null, video = null }) {
  const w = {
    setInterval, clearInterval, setTimeout, clearTimeout,
    flutter_inappwebview: { callHandler(name, ...args) { handlerCalls.push([name, ...args]); } },
  };
  if (jw) w.jwplayer = () => jw;
  w.document = { querySelector: (sel) => (sel === 'video' ? video : null) };
  w.window = w;
  return w;
}

const JA = { name: 'Japanese', language: 'ja' };
const HI = { name: 'Hindi', language: 'hin' };

const scenarios = {
  // JW set up, idle, never autostarting: the handover starts it at the second.
  'jw-idle': () => { const jw = makeJw(); return { jw, page: makeWindow({ jw }) }; },
  // JW not set up for 1 s: the script waits for it rather than the <video>.
  'jw-late': () => {
    const jw = makeJw({ setUpAfter: 1000 });
    return { jw, page: makeWindow({ jw, video: makeVideo({ readyState: 1 }) }) };
  },
  // No JW: a bare video whose metadata arrives later.
  'video-only': () => {
    const video = makeVideo({ readyState: 0, metadataAfter: 300 });
    return { video, page: makeWindow({ video }) };
  },
  // Audio: Japanese playing, Hindi listed second.
  'jw-audio': () => {
    const jw = makeJw({ state: 'playing', tracks: [JA, HI], current: 0 });
    return { jw, page: makeWindow({ jw }) };
  },
  // HTML5 audioTracks with Hindi second.
  'video-audio': () => {
    const tracks = [{ label: 'Japanese', language: 'ja', enabled: true },
      { label: 'Hindi', language: 'hi', enabled: false }];
    const video = makeVideo({ readyState: 1, audioTracks: tracks });
    return { video, page: makeWindow({ video }) };
  },
};

// What JW 8.33 / hls.js 1.4 does on the fireplayer page: the tracks are
// announced while the stream is still loading, with no track current yet
// (-1); a switch asked for then makes JW announce them again at once. The
// stream attaches 600 ms in (track 0 current), playback starts and JW
// announces them again.
scenarios['jw-audio-unattached'] = () => {
  const jw = makeJw({ state: 'buffering', tracks: [JA, HI], current: -1 });
  let attached = false;
  jw.setCurrentAudioTrack = (i) => {
    log.push(['jw.setCurrentAudioTrack', i]);
    if (log.length > 500) return; // a runaway loop, cut short to report it
    if (!attached) { jw.fire('audioTracks', {}); return; }
    jw.current = i;
    setTimeout(() => jw.fire('audioTrackChanged', { currentTrack: i, tracks: jw.tracks }), 10);
  };
  setTimeout(() => jw.fire('audioTracks', {}), 300);
  setTimeout(() => {
    attached = true; jw.current = 0; jw.state = 'playing';
    jw.fire('firstFrame', {});
  }, 600);
  return { jw, page: makeWindow({ jw }) };
};

scenarios['jw-audio-viewer'] = scenarios['jw-audio'];

// A Japanese track whose name mentions English, listed before the real
// English track, then a Gujarati one by its three-letter code.
scenarios['jw-audio-mislabel'] = () => {
  const jw = makeJw({ state: 'playing', current: 0, tracks: [
    { name: 'Japanese (English subs)', language: 'jpn' },
    { name: 'English', language: 'eng' },
    { name: 'Track 3', language: 'guj' },
  ] });
  return { jw, page: makeWindow({ jw }) };
};

const made = scenarios[scenario];
if (!made) { console.error('unknown scenario ' + scenario); process.exit(2); }
const world = made();
vm.runInNewContext(script, world.page);

// Run the same script again: it must not start the video twice.
setTimeout(() => vm.runInNewContext(script, world.page), 50);

// The viewer picks Japanese in the page's own menu, after things settled.
if (scenario === 'jw-audio-viewer') {
  setTimeout(() => {
    world.jw.current = 0;
    world.jw.fire('audioTrackChanged', { currentTrack: 0, tracks: world.jw.tracks });
    // A late tracks event must not undo it.
    setTimeout(() => world.jw.fire('audioTracks', {}), 50);
  }, 2200);
}

setTimeout(() => {
  const out = { log, handlerCalls };
  if (world.jw) Object.assign(out, { state: world.jw.state, position: world.jw.position, audio: world.jw.current });
  if (world.video) {
    Object.assign(out, {
      currentTime: world.video.currentTime,
      paused: world.video.paused,
      enabled: world.video.audioTracks ? world.video.audioTracks.map((t) => t.enabled) : null,
    });
  }
  console.log(JSON.stringify(out));
}, 3000);
