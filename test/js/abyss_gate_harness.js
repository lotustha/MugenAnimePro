// Runs the app's abyss gate script against a stand-in page and prints what
// it did, as JSON. Driven by test/abyss_gate_behaviour_test.dart, which holds
// the expectations; nothing is asserted here.
//
//   node abyss_gate_harness.js <file holding the script text>
//
// The page is a fake: a clock moved by hand, one <video> that records every
// call made on it (and every read or write of `muted` / `volume`), and the
// handful of document members the script touches. It says what the SCRIPT
// does in each situation. It says nothing about what the real player does.
'use strict';

const fs = require('fs');
const vm = require('vm');

const script = fs.readFileSync(process.argv[2], 'utf8');
const STEP = 50; // ms of fake time per step; the script ticks every 250

function error(name) {
  const e = new Error(name);
  e.name = name;
  return e;
}

/// A media element that counts everything done to it.
function fakeVideo(page) {
  const listeners = {};
  let muted = false;
  let volume = 1;
  const v = {
    paused: true,
    ended: false,
    currentTime: 0,
    currentSrc: '',
    src: '',
    error: null,
    // Set by a scenario: decides what one play() call does.
    onPlay: null,
    // True while the fake is "rendering frames": currentTime follows the clock.
    running: false,
    log: {
      plays: [], // fake-clock time of each play() call
      pauses: 0,
      muteReads: 0,
      muteWrites: 0,
      volumeReads: 0,
      volumeWrites: 0,
    },
    get muted() { v.log.muteReads++; return muted; },
    set muted(x) { v.log.muteWrites++; muted = x; },
    get defaultMuted() { v.log.muteReads++; return false; },
    set defaultMuted(x) { v.log.muteWrites++; },
    get volume() { v.log.volumeReads++; return volume; },
    set volume(x) { v.log.volumeWrites++; volume = x; },
    addEventListener(type, fn) { (listeners[type] = listeners[type] || []).push(fn); },
    removeEventListener(type, fn) {
      listeners[type] = (listeners[type] || []).filter((f) => f !== fn);
    },
    emit(type) {
      for (const fn of (listeners[type] || []).slice()) fn({ type, target: v });
    },
    play() {
      v.log.plays.push(page.now());
      return v.onPlay ? v.onPlay(v) : Promise.resolve();
    },
    pause() { v.log.pauses++; v.paused = true; v.running = false; },
    // What a real element does when playback actually begins.
    begin() { v.paused = false; v.running = true; v.emit('playing'); },
    // What the load algorithm does when the player sets a new source.
    reload(src) { v.paused = true; v.running = false; v.currentSrc = src; },
  };
  return v;
}

function makePage(host) {
  let now = 1700000000000;
  const start = now;
  const timers = new Map();
  let nextTimer = 1;
  const docListeners = {};
  const page = {
    now: () => now - start,
    video: null, // what querySelector('video') finds
    overlay: null, // what getElementById('overlay') finds
    hidden: false,
    timersEverSet: 0,
    liveTimers: () => timers.size,
    // A viewer's (trusted) or a script's (untrusted) input event.
    input(type, trusted) {
      for (const fn of (docListeners[type] || []).slice()) {
        fn({ type, isTrusted: trusted });
      }
    },
  };
  const nativeOpen = function open() { return null; };
  const document = {
    get hidden() { return page.hidden; },
    getElementById: (id) => (id === 'overlay' ? page.overlay : null),
    querySelector: (sel) => (/video/.test(sel) ? page.video : null),
    addEventListener(type, fn) {
      (docListeners[type] = docListeners[type] || []).push(fn);
    },
  };
  const sandbox = {
    location: { hostname: host },
    document,
    open: nativeOpen,
    Date: { now: () => now },
    setInterval(fn, ms) {
      const id = nextTimer++;
      page.timersEverSet++;
      timers.set(id, { fn, ms, due: now + ms });
      return id;
    },
    clearInterval(id) { timers.delete(id); },
  };
  sandbox.window = sandbox;
  page.window = sandbox;
  page.nativeOpen = nativeOpen;
  page.run = () => vm.runInNewContext(script, sandbox);
  page.advance = async (ms) => {
    const until = now + ms;
    while (now < until) {
      now += STEP;
      const v = page.video;
      if (v && v.running) v.currentTime += STEP / 1000;
      for (const [id, t] of Array.from(timers)) {
        if (timers.has(id) && now >= t.due) {
          t.due += t.ms;
          t.fn();
        }
      }
      // Promise callbacks (a play() that settled) run before the next step.
      await new Promise((r) => setImmediate(r));
    }
  };
  return page;
}

/// The usual video.js page: a <video> with a source, no overlay, no jwplayer.
function videoPage(host) {
  const page = makePage(host === undefined ? 'player.abyssplayer.com' : host);
  page.video = fakeVideo(page);
  page.video.currentSrc = 'https://cdn.example/v.mp4#mp4/chunk/1/9/2097152/720p/h264';
  return page;
}

function report(page) {
  const v = page.video;
  return {
    liveTimers: page.liveTimers(),
    plays: v ? v.log.plays : [],
    pauses: v ? v.log.pauses : 0,
    paused: v ? v.paused : null,
    muteReads: v ? v.log.muteReads : 0,
    muteWrites: v ? v.log.muteWrites : 0,
    volumeReads: v ? v.log.volumeReads : 0,
    volumeWrites: v ? v.log.volumeWrites : 0,
  };
}

const scenarios = {
  // Fresh page: no <video>, then one without a source, then a source. The
  // start takes 300 ms. The viewer pauses five seconds in.
  async startsOnce() {
    const page = makePage('player.abyssplayer.com');
    page.run();
    await page.advance(1000);
    const v = fakeVideo(page);
    v.onPlay = (el) => {
      el.paused = false; // at once, as a real play() does
      return new Promise((res) => {
        el.resolve = res;
      });
    };
    page.video = v;
    await page.advance(1000);
    const beforeSource = v.log.plays.length;
    v.currentSrc = 'https://cdn.example/v.mp4';
    await page.advance(300);
    v.begin();
    v.resolve();
    await page.advance(5000);
    const timersAfterStart = page.liveTimers();
    v.pause(); // the viewer
    v.log.pauses = 0;
    await page.advance(30000);
    return { ...report(page), beforeSource, timersAfterStart };
  },

  // The player is asked through video.js when there is one.
  async prefersThePlayer() {
    const page = videoPage();
    const v = page.video;
    const player = { plays: 0, mutedCalls: 0, volumeCalls: 0 };
    page.window.videojs = {
      getAllPlayers: () => [{
        el: () => ({ querySelector: () => v }),
        play() {
          player.plays++;
          v.begin();
          return Promise.resolve();
        },
        muted() { player.mutedCalls++; return false; },
        volume() { player.volumeCalls++; return 1; },
      }],
    };
    page.run();
    await page.advance(10000);
    return { ...report(page), player };
  },

  // play() flips `paused` at once; 680 ms later the player re-sets its source
  // (settling on a quality), which stops the video and rejects the request.
  async sourceResetAfterTheAsk() {
    const page = videoPage();
    const v = page.video;
    let n = 0;
    v.onPlay = (el) => {
      n++;
      el.paused = false;
      if (n === 1) {
        return new Promise((res, rej) => {
          el.reject = rej;
        });
      }
      el.begin();
      return Promise.resolve();
    };
    page.run();
    await page.advance(250 + 680);
    const playsBeforeReset = v.log.plays.length;
    const timersBeforeReset = page.liveTimers();
    v.reload('https://cdn.example/v.mp4#mp4/chunk/1/9/2097152/480p/h264');
    v.reject(error('AbortError'));
    await page.advance(20000);
    return { ...report(page), playsBeforeReset, timersBeforeReset };
  },

  // Every request is rejected at once, for a minute.
  async alwaysRejected() {
    const page = videoPage();
    page.video.onPlay = () => Promise.reject(error('AbortError'));
    page.run();
    await page.advance(60000);
    return report(page);
  },

  // A request that never settles and never starts anything.
  async neverSettles() {
    const page = videoPage();
    page.video.onPlay = () => new Promise(() => {});
    page.run();
    await page.advance(19000);
    const timersAt19s = page.liveTimers();
    await page.advance(2000);
    return { ...report(page), timersAt19s };
  },

  // The web view wants a gesture.
  async notAllowed() {
    const page = videoPage();
    page.video.onPlay = () => Promise.reject(error('NotAllowedError'));
    page.run();
    await page.advance(30000);
    return report(page);
  },

  // The element is in the error state when it is first seen.
  async mediaError() {
    const page = videoPage();
    page.video.error = { code: 4 };
    page.run();
    await page.advance(30000);
    return report(page);
  },

  // The first request is rejected, and then the media fails.
  async mediaErrorAfterAnAsk() {
    const page = videoPage();
    page.video.onPlay = (el) => {
      el.error = { code: 2 };
      return Promise.reject(error('NotSupportedError'));
    };
    page.run();
    await page.advance(30000);
    return report(page);
  },

  // Under the Downloads page, or in the background, the whole time.
  async hiddenThroughout() {
    const page = videoPage();
    page.hidden = true;
    page.video.onPlay = (el) => {
      el.begin();
      return Promise.resolve();
    };
    page.run();
    await page.advance(30000);
    return report(page);
  },

  // Hidden for five seconds, then shown.
  async shownInTime() {
    const page = videoPage();
    page.hidden = true;
    page.video.onPlay = (el) => {
      el.begin();
      return Promise.resolve();
    };
    page.run();
    await page.advance(5000);
    const playsWhileHidden = page.video.log.plays.length;
    page.hidden = false;
    await page.advance(10000);
    return { ...report(page), playsWhileHidden };
  },

  // Hidden for longer than the script waits, then shown.
  async shownTooLate() {
    const page = videoPage();
    page.hidden = true;
    page.video.onPlay = (el) => {
      el.begin();
      return Promise.resolve();
    };
    page.run();
    await page.advance(25000);
    page.hidden = false;
    await page.advance(30000);
    return report(page);
  },

  // The viewer got there first: it is playing when the script first looks.
  async alreadyPlaying() {
    const page = videoPage();
    page.video.begin();
    page.run();
    await page.advance(2000);
    const timersAfter2s = page.liveTimers();
    page.video.pause();
    page.video.log.pauses = 0;
    await page.advance(30000);
    return { ...report(page), timersAfter2s };
  },

  // The first request is rejected; before the next one the viewer touches
  // the player.
  async viewerTouches() {
    const page = videoPage();
    page.video.onPlay = () => Promise.reject(error('AbortError'));
    page.run();
    await page.advance(500);
    page.input('pointerdown', true);
    await page.advance(30000);
    return report(page);
  },

  // The same, but the "touch" is one the page made up itself.
  async scriptedTouchIsNotTheViewer() {
    const page = videoPage();
    page.video.onPlay = () => Promise.reject(error('AbortError'));
    page.run();
    await page.advance(500);
    page.input('pointerdown', false);
    await page.advance(30000);
    return report(page);
  },

  // A player that never gets a source.
  async noSource() {
    const page = makePage('abysscdn.com');
    page.video = fakeVideo(page);
    page.run();
    await page.advance(59000);
    const timersAt59s = page.liveTimers();
    await page.advance(2000);
    return { ...report(page), timersAt59s };
  },

  // The script injected twice into one frame.
  async runsOncePerFrame() {
    const page = videoPage();
    page.video.onPlay = () => new Promise(() => {});
    page.run();
    page.run();
    await page.advance(1000);
    return { ...report(page), timersEverSet: page.timersEverSet };
  },

  // The older embed: an overlay that takes two clicks to go, then a jwplayer.
  async overlayThenJwplayer() {
    const page = videoPage('abyss.to');
    let clicks = 0;
    page.overlay = {
      onclick() {
        clicks++;
        if (clicks >= 2) page.overlay = null;
      },
    };
    const jw = { plays: 0, state: 'idle' };
    page.window.jwplayer = () => ({
      getState: () => jw.state,
      play() {
        jw.plays++;
        jw.state = 'buffering';
      },
    });
    page.run();
    await page.advance(5000);
    const opened = page.window.open('https://ads.example/');
    return {
      ...report(page),
      clicks,
      jwPlays: jw.plays,
      openReplaced: page.window.open !== page.nativeOpen,
      openAsString: String(page.window.open),
      openReturnsAWindow: !!opened && opened.closed === false,
    };
  },

  // The older embed in a hidden web view.
  async overlayWhileHidden() {
    const page = videoPage('abyss.to');
    let clicks = 0;
    page.hidden = true;
    page.overlay = { onclick() { clicks++; } };
    page.run();
    await page.advance(5000);
    return { ...report(page), clicks };
  },

  // Which hosts the script acts on at all.
  async hosts() {
    const out = {};
    for (const host of [
      'player.abyssplayer.com', 'zplay.abyssplayer.com', 'abyssplayer.com',
      'abyss.to', 'www.abyss.to', 'abysscdn.com', 'ABYSSCDN.COM',
      '', 'example.com', 'megaplay.buzz', 'vidwish.live', 'animesalt.cx',
      'notabyss.top', 'abyss.top', 'abyss.tools', 'notabyss.tools',
      'abyss.tools.example', 'myabysscdn.evil.example',
      'abyss.to.evil.example', 'abysscdn.com.evil.example',
      'notabyss.to', 'xabysscdn.com', 'abyssplayer.com.co', 'abyssplayerxcom',
    ]) {
      const page = videoPage(host);
      page.video.onPlay = (el) => {
        el.begin();
        return Promise.resolve();
      };
      page.run();
      await page.advance(1000);
      out[host] = {
        gate: page.window.__abyssGate === true,
        timers: page.timersEverSet,
        openReplaced: page.window.open !== page.nativeOpen,
        plays: page.video.log.plays.length,
      };
    }
    return out;
  },
};

(async () => {
  const results = {};
  for (const [name, run] of Object.entries(scenarios)) {
    try {
      results[name] = await run();
    } catch (e) {
      results[name] = { harnessError: String((e && e.stack) || e) };
    }
  }
  process.stdout.write(JSON.stringify(results));
})();
