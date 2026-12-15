import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Embed hosts that refuse to run as the top-level document.
///
/// Their page opens with an anti-hotlink guard along the lines of
/// `if (top.location == self.location && !/\.abyss\.to$/.test(hostname))
/// window.location = "https://abyss.to"`, so navigating the webview straight at
/// the embed leaves a blank player — the guard fires before the player is ever
/// constructed. Loading the same URL inside an iframe makes `top.location`
/// differ from `self.location` and the player initialises normally, which is
/// also how the source site serves it.
///
/// Titles whose first server is an unguarded host (e.g. as-cdn21.top) played
/// fine and hid this; movies that only expose abyss servers never played.
///
/// Shared between the watch view (which decides how to load the embed) and
/// `WatchAnimeController.canSeek` (a wrapped embed keeps its `<video>` in a
/// cross-origin iframe, so the party follow engine cannot seek or pause it) —
/// one function, so the two judgements cannot drift.
///
/// Two families: the abyss one, matched EXACTLY by [isAbyssEmbed] (the same
/// rule [abyssGateJs] applies in JavaScript), and anikoto's players, still
/// matched by name.
bool needsIframeWrapper(String url) {
  if (isAbyssEmbed(url)) return true;
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  // anikoto's players are built to be framed by anikoto.cz, not opened as a
  // document; same treatment.
  return host.contains('megaplay') ||
      host.contains('vidtube') ||
      host.contains('vidwish') ||
      host.contains('vidstream');
}

/// The domains the abyss player is served from. A host is an abyss one when
/// it IS one of these or ends in `.` plus one of these
/// (`player.abyssplayer.com`).
///
/// Never a substring test. That is what this was, and `notabyss.top`,
/// `abyss.tools` and `myabysscdn.evil.example` all passed it -- which is the
/// question that decides where [abyssGateJs] acts.
const abyssDomains = ['abyssplayer.com', 'abyss.to', 'abysscdn.com'];

/// Whether [host] (a bare hostname) is on one of the [abyssDomains].
bool isAbyssHost(String host) {
  final h = host.trim().toLowerCase();
  if (h.isEmpty) return false;
  return abyssDomains.any((d) => h == d || h.endsWith('.$d'));
}

/// Whether [url] is an abyss player embed.
bool isAbyssEmbed(String url) =>
    isAbyssHost(Uri.tryParse(url.trim())?.host ?? '');

/// [isAbyssHost] as the first two statements of a script that is injected
/// into every frame of a web view: it returns from the enclosing function on
/// any other host. [abyssGateJs] opens with this text, so there is one host
/// rule in JavaScript, and test/abyss_gate_behaviour_test.dart holds it
/// against [isAbyssHost].
const abyssHostGuardJs = r'''
  var h = (location.hostname || '').toLowerCase();
  if (!/(^|\.)(abyssplayer\.com|abyss\.to|abysscdn\.com)$/.test(h)) return;''';

/// Walks the abyss player past its tap gate so it starts on its own.
///
/// Two generations of the embed are handled, because either can still be
/// served:
///
/// The older one covers the video with an `#overlay` whose onclick/ontouchend
/// pops one ad per tap via `window.open` (two in its list), and only removes
/// itself once the list is spent -- so a viewer's first taps "do nothing". On
/// touch screens it then never calls play either. Popups are already refused
/// by this webview, so the taps were only ever lost, never an ad shown. Behind
/// the overlay sits a jwplayer.
///
/// The current one ("player-v5", 2026-12) is video.js: no overlay, no
/// jwplayer, just a `<video>` that sits PAUSED under a big play button. It is
/// NOT muted (measured in NooN's web view, Galaxy S25 Ultra, fresh storage:
/// muted=false, paused=true, no `player.prefs`). An earlier note here said it
/// was; that measurement had been made after a test script set
/// `video.muted = true`, which the player took as the viewer's choice and
/// saved.
///
/// So this script only ever starts playback. It NEVER reads or writes mute or
/// volume, on the element or through the player:
///
/// - The player keeps `{"volume":1,"muted":true}` in
///   `localStorage['player.prefs']`, and saves it when a script sets
///   `video.muted` just as when the viewer uses its own control. A muted
///   start "as a fallback" would mute every later episode.
/// - Unmuting the element while those prefs say muted gives sound under a
///   speaker icon that still says muted, and a viewer who muted last night
///   would get sound on the next episode.
///
/// What it does for the video.js player, each quarter second, once the
/// `<video>` has a source:
///
/// - Asks for a start through the player (`videojs.getAllPlayers()[0]`) when
///   there is one, else on the element. One request at a time.
/// - "Started" is playback SEEN: a `playing` event, or the element not paused
///   with its time moving on two ticks running. Not `play()` having been
///   called -- that flips `paused` at once, and the player re-setting its
///   source while it settles on a quality then leaves the video stopped with
///   nobody asking again.
/// - Once started it stops for good, so a viewer who pauses is never played
///   over. So does a touch or a key from the viewer before that.
/// - A request the page rejects is asked again, at most five in all, each
///   after a longer wait (1, 2, 4, 8 seconds). One the web view refuses for
///   want of a gesture (`NotAllowedError`) is the end of it, quietly: the
///   viewer taps. A media error ends it too.
/// - It has 20 seconds by the clock from the first sight of a source, and the
///   whole script 60 seconds from its start to see one. By the clock, not by
///   ticks: a hidden web view has its timers slowed.
/// - Nothing is asked of a hidden document (`document.hidden`): the app is in
///   the background or a page is open over the player. If the page is shown
///   again within the time above, it carries on.
///
/// Injected at document start into every frame of a wrapped embed (the player
/// lives in the wrapper's cross-origin iframe; see `playerUserScripts`). It
/// opens with [abyssHostGuardJs] and bails on any host [isAbyssHost] would
/// not match. That is narrower than [needsIframeWrapper] here, which also
/// wraps anikoto's players: their frames are handed the script and it returns
/// before touching them.
///
/// `window.open` must still stringify as native: the page compares it against
/// `function open() { [native code] }` and treats a mismatch as an
/// ad-blocking extension.
///
/// The string is the same as NooN's (61e11ff). What it does is tested by
/// running it in Node against a stand-in page
/// (test/abyss_gate_behaviour_test.dart, skipped where there is no `node`);
/// what the real player does with it is seen on a device -- in this app it has
/// not been.
const abyssGateJs = '\n(function () {$abyssHostGuardJs'
    r'''

  if (window.__abyssGate) return;
  window.__abyssGate = true;
  var popup = { focus: function () {}, close: function () {}, closed: false };
  var open = function open() { return popup; };
  open.toString = function () { return 'function open() { [native code] }'; };
  try { window.open = open; } catch (e) {}

  var GAPS = [1000, 2000, 4000, 8000];
  var stopAt = Date.now() + 60000;
  var seenAt = 0;
  var asks = 0;
  var asking = false;
  var nextAt = 0;
  var watched = null;
  var lastT = -1;
  var moving = 0;
  var touched = false;

  function end() { clearInterval(timer); }
  function onTouch(e) { if (e && e.isTrusted) touched = true; }
  ['pointerdown', 'touchstart', 'mousedown', 'keydown'].forEach(function (t) {
    try { document.addEventListener(t, onTouch, true); } catch (e) {}
  });
  function vjs() {
    try {
      var all = window.videojs && window.videojs.getAllPlayers &&
          window.videojs.getAllPlayers();
      return (all && all[0]) || null;
    } catch (e) { return null; }
  }
  function videoOf(p) {
    var v = null;
    try {
      var el = p && p.el && p.el();
      v = el && el.querySelector &&
          (el.querySelector('video.vjs-tech') || el.querySelector('video'));
    } catch (e) {}
    return v || document.querySelector('video');
  }
  function settled(e) {
    asking = false;
    nextAt = Date.now() + GAPS[Math.min(asks, GAPS.length) - 1];
    if (e && e.name === 'NotAllowedError') end();
  }
  function ask(p, v) {
    asks++;
    asking = true;
    try {
      var started = (p && typeof p.play === 'function') ? p.play() : v.play();
      if (started && typeof started.then === 'function') {
        started.then(function () { settled(null); }, settled);
      } else {
        settled(null);
      }
    } catch (e) { settled(e); }
  }
  function start(now, hidden) {
    var p = vjs();
    var v = videoOf(p);
    if (!v || !(v.currentSrc || v.src)) return;
    if (!seenAt) { seenAt = now; stopAt = now + 20000; }
    if (v !== watched) {
      watched = v; lastT = -1; moving = 0;
      try { v.addEventListener('playing', end); } catch (e) {}
    }
    if (v.error || touched) { end(); return; }
    if (!v.paused) {
      var t = v.currentTime;
      moving = (lastT >= 0 && t > lastT && t - lastT < 2) ? moving + 1 : 0;
      lastT = t;
      if (moving >= 2) end();
      return;
    }
    lastT = -1; moving = 0;
    if (asking) return;
    if (asks >= 5) { end(); return; }
    if (hidden || now < nextAt) return;
    ask(p, v);
  }
  var timer = setInterval(function () {
    var now = Date.now();
    if (now > stopAt) { end(); return; }
    var hidden = document.hidden === true;
    var o = document.getElementById('overlay');
    if (o && typeof o.onclick === 'function') {
      if (!hidden) { try { o.onclick(); } catch (e) {} }
    } else if (!o && typeof window.jwplayer === 'function') {
      try {
        var p = window.jwplayer();
        var s = p && p.getState && p.getState();
        if (s === 'playing' || s === 'buffering') { end(); return; }
        if (!hidden && p && p.play) p.play();
      } catch (e) {}
    } else if (!o) {
      start(now, hidden);
    }
  }, 250);
})();
''';

/// The Mega file host's own domains. Nothing else is "a Mega link".
const _megaHosts = ['mega.nz', 'mega.io', 'mega.co.nz'];

/// Mega links leave the embedded player entirely and open externally.
///
/// Decided by the HOST. This was `url.contains('mega')`, which is also true
/// of every megaplay.buzz player URL and of any ad link that names megaplay
/// in its path or query -- and being "a Mega link" is the one thing that gets
/// a navigation out of the player and into the browser. So on a megaplay
/// episode a single tap on the video opened the ad it would otherwise have
/// had blocked (inkvm.com in Chrome, 2026-12-14).
bool isMegaUrl(String url) {
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  if (host.isEmpty) return false;
  return _megaHosts.any((h) => host == h || host.endsWith('.$h'));
}

/// True when [a] and [b] parse to the same non-empty host.
bool sameHost(String a, String b) {
  final ha = Uri.tryParse(a)?.host.toLowerCase();
  final hb = Uri.tryParse(b)?.host.toLowerCase();
  return ha != null && ha.isNotEmpty && ha == hb;
}

/// Whether a failed request was the player document itself rather than
/// something the embed pulled in alongside it.
///
/// `isForMainFrame` answers this for a direct navigation. It is not enough for
/// guarded hosts: those load inside a wrapper document, so the embed is an
/// iframe and reports false. For those, match the document by path.
///
/// Matching by HOST was the first attempt and it was wrong. An embed pulls
/// plenty of things from its own domain, and a single 404 on any of them --
/// a favicon, an ad call -- retired the server. On episodes with only one
/// server that meant an instant "player ran out of memory" panel on first
/// load, every time, which a manual reload then cleared. The failing
/// subresource has to be the player itself before it can condemn the host.
bool isPlayerFrame(WebResourceRequest request, String playerUrl) {
  if (request.isForMainFrame == true) return true;
  final failed = Uri.tryParse(request.url.toString());
  final player = Uri.tryParse(playerUrl);
  if (failed == null || player == null) return false;
  return failed.host == player.host && failed.path == player.path;
}
