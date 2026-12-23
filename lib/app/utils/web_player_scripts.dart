/// JavaScript the watch page runs in a direct (not wrapped) embed's page: the
/// handover start and the app's audio order. Wrapped embeds (abyss, megaplay and
/// anikoto's vidtube / vidwish / vidstream players: `needsIframeWrapper`)
/// keep their player in a cross-origin iframe these cannot reach.
///
/// Both are written for the page the main Hindi servers serve: a fireplayer
/// page running JW Player 8 (`jwplayer()`), whose API has audio tracks
/// (`getAudioTracks`, `setCurrentAudioTrack`, the `audioTracks` and
/// `audioTrackChanged` events) and a `seek` that starts an idle player. A
/// page with a bare `<video>` gets the HTML5 equivalents. Run in Node
/// against stand-in pages by test/web_player_scripts_test.dart.
library;

import 'dart:convert';

import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart'
    show audioThreeLetterCodes;

/// Starts the web player at [seconds] after a handover from the built-in
/// player (by hand, or the built-in player failing mid-episode), instead of
/// waiting for the page to start itself.
///
/// Why it is needed: the page is only ever told `autoPlay=1`. JW Player on a
/// phone treats autostart as "play once viewable" (`playOnViewable`): it
/// waits for an IntersectionObserver report of at least half the player on
/// screen in a visible document. A webview made while the app is sideways
/// and immersive -- the built-in player's fullscreen -- can sit there with
/// that report never arriving, and nothing else ever presses play: the
/// resume seek ([NativePlaybackDriver.onWebProgress]) waits for a
/// `timeupdate`, which only a playing video sends. So the viewer got a
/// still, unplayed page.
///
/// This presses play itself, at the second: `jwplayer().seek(s)` (which
/// starts an idle JW player there) once the player is set up, else on a
/// bare `<video>` a `currentTime` once its metadata is in and `play()`.
/// Once per page; a second call only moves the target.
String webHandoverJs(int seconds) {
  final at = seconds < 0 ? 0 : seconds;
  return '''
(function(at){
  var w = window;
  if (w.__kiroHandover) { w.__kiroHandover.at = at; return; }
  var h = w.__kiroHandover = { at: at, started: false };
  function jw(){
    try { return typeof w.jwplayer === 'function' ? w.jwplayer() : null; }
    catch (e) { return null; }
  }
  function jwSetUp(p){
    try {
      return !!(p && typeof p.getState === 'function' && typeof p.play === 'function'
        && typeof p.getPlaylistItem === 'function' && p.getPlaylistItem());
    } catch (e) { return false; }
  }
  function playing(p){
    try { var s = p.getState(); return s === 'playing' || s === 'buffering'; }
    catch (e) { return false; }
  }
  function startJw(p){
    h.started = true;
    try {
      if (h.at > 0) p.seek(h.at);
      if (!playing(p)) p.play(true);
    } catch (e) {}
    // A play the page turned down (it was still loading) is asked again.
    setTimeout(function(){ try { if (!playing(p)) p.play(true); } catch (e) {} }, 2500);
  }
  function startVideo(v){
    h.started = true;
    function go(){
      try { if (h.at > 0 && Math.abs((v.currentTime || 0) - h.at) > 2) v.currentTime = h.at; } catch (e) {}
      try { var r = v.play(); if (r && r.catch) r.catch(function(){}); } catch (e) {}
    }
    if (v.readyState >= 1) go(); else v.addEventListener('loadedmetadata', go, { once: true });
  }
  var tries = 0;
  var t = setInterval(function(){
    tries++;
    var p = jw();
    if (jwSetUp(p)) { clearInterval(t); startJw(p); return; }
    // No JW on this page (or not set up after 3 s): the bare video.
    if (!p || tries > 12) {
      var v = document.querySelector('video');
      if (v && (!p || v.currentSrc || v.src)) { clearInterval(t); startVideo(v); return; }
    }
    if (tries > 80) clearInterval(t);
  }, 250);
})($at);
''';
}

/// Puts a multi-audio stream on the track the app's audio order asks for
/// ([audioWantOrder]: the [preferredLanguage], then [sessionPick], the
/// language the viewer last changed to by hand, then English; Hindi first
/// when no language was chosen) as soon as the page lists its tracks -- the
/// same rule as the built-in player ([pickStartAudio]). A track the viewer
/// then picks in the page is left alone for the rest of the page, and
/// reported to the app through the `onAudioPicked` handler (language, name)
/// so the built-in player and the next episode keep it.
String webAudioPreferenceJs({
  AudioPick? sessionPick,
  String? preferredLanguage,
  bool hindiFirst = true,
}) {
  final order = audioWantOrder(
    preferredLanguage: preferredLanguage,
    handPick: sessionPick,
    hindiFirst: hindiFirst,
  );
  final wants = _asciiJson([for (final w in order) w.toJson()]);
  final three = _asciiJson(audioThreeLetterCodes);
  return '''
(function(wants, three){
  var w = window;
  if (w.__kiroAudio) return;
  w.__kiroAudio = { viewerPicked: false, ours: -1, oursAt: 0, settled: false };
  var a = w.__kiroAudio;
  function code(t){
    var l = String((t && (t.language || t.lang || t.srclang)) || '').trim().toLowerCase().split(/[-_]/)[0];
    if (!l || l === 'und') return null;
    return three[l] || l;
  }
  function name(t){ return String((t && (t.name || t.label)) || ''); }
  // A track with a code is judged by it alone; only Hindi keeps reading the
  // name as well (the older rule, see audioIsLanguage).
  function inLanguage(t, want){
    var c = code(t);
    if (c === want.language) return true;
    if (c && want.language !== 'hi') return false;
    var n = name(t).toLowerCase();
    if (!n) return false;
    for (var k = 0; k < want.words.length; k++) if (n.indexOf(want.words[k]) >= 0) return true;
    return false;
  }
  function find(tracks, want){
    var i, p = want.pick;
    if (p) {
      for (i = 0; i < tracks.length; i++) {
        if (code(tracks[i]) === p.language && name(tracks[i]) === p.label) return i;
      }
      for (i = 0; i < tracks.length; i++) {
        if (p.language ? code(tracks[i]) === p.language : name(tracks[i]) === p.label) return i;
      }
      return -1;
    }
    for (i = 0; i < tracks.length; i++) if (inLanguage(tracks[i], want)) return i;
    return -1;
  }
  function wanted(tracks){
    for (var j = 0; j < wants.length; j++) {
      var i = find(tracks, wants[j]);
      if (i >= 0) return i;
    }
    return -1;
  }
  function report(t){
    try { w.flutter_inappwebview && w.flutter_inappwebview.callHandler('onAudioPicked', code(t), name(t)); } catch (e) {}
  }
  function applyJw(p){
    if (a.viewerPicked) return;
    var tracks;
    try { tracks = p.getAudioTracks(); } catch (e) { return; }
    if (!tracks || tracks.length < 2) return;
    // From now on a change the page reports is the viewer's -- once the
    // page has had a moment to settle on its own default.
    if (!a.settleTimer) a.settleTimer = setTimeout(function(){ a.settled = true; }, 1500);
    var i = wanted(tracks);
    if (i < 0) return;
    var cur;
    try { cur = p.getCurrentAudioTrack(); } catch (e) { return; }
    if (cur === i) return;
    // No track yet: the stream is not attached, and a switch asked for now
    // makes JW announce its tracks again at once -- which asked again, a few
    // hundred times, and left the audio of a seek never loaded (the web
    // player stuck on a spinner). The tracks are announced again once the
    // stream is attached; it is chosen then.
    if (typeof cur !== 'number' || cur < 0) return;
    // Asked already, and JW not done switching yet.
    if (a.ours === i && Date.now() - a.oursAt < 3000) return;
    a.ours = i; a.oursAt = Date.now();
    try { p.setCurrentAudioTrack(i); } catch (e) {}
  }
  function watchJw(p){
    try {
      p.on('audioTracks', function(){ applyJw(p); });
      p.on('firstFrame', function(){ applyJw(p); });
      p.on('audioTrackChanged', function(e){
        var i = e && typeof e.currentTrack === 'number' ? e.currentTrack : -1;
        // The page settling on its default, or our own change answering.
        if (!a.settled) return;
        if (i === a.ours && Date.now() - a.oursAt < 3000) return;
        if (Date.now() - a.oursAt < 400) return;
        var tracks = (e && e.tracks) || (p.getAudioTracks && p.getAudioTracks()) || [];
        if (i < 0 || !tracks[i]) return;
        a.viewerPicked = true;
        report(tracks[i]);
      });
    } catch (e) {}
    applyJw(p);
  }
  function applyVideo(v){
    var list = v.audioTracks;
    if (!list || list.length < 2) return false;
    var tracks = [];
    for (var j = 0; j < list.length; j++) tracks.push(list[j]);
    var i = wanted(tracks);
    if (i < 0) return true;
    for (var k = 0; k < tracks.length; k++) tracks[k].enabled = (k === i);
    return true;
  }
  var tries = 0;
  var t = setInterval(function(){
    tries++;
    var p = null;
    try { p = typeof w.jwplayer === 'function' ? w.jwplayer() : null; } catch (e) {}
    if (p && typeof p.on === 'function' && typeof p.getAudioTracks === 'function') {
      clearInterval(t); watchJw(p); return;
    }
    var v = document.querySelector('video');
    if (v && applyVideo(v)) { clearInterval(t); return; }
    if (tries > 80) clearInterval(t);
  }, 250);
})($wants, $three);
''';
}

/// [value] as JSON with every non-ASCII character escaped, so the script
/// reads the same whatever encoding the page is in.
String _asciiJson(Object? value) {
  final out = StringBuffer();
  for (final unit in jsonEncode(value).codeUnits) {
    if (unit < 0x80) {
      out.writeCharCode(unit);
    } else {
      out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
    }
  }
  return out.toString();
}
