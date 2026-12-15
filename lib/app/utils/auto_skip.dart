/// Auto-skip: pressing the player's own "Skip Intro" / "Skip Outro" for the
/// viewer.
///
/// The embeds draw those buttons themselves (fireplayer shows "Skip Intro"
/// over the opening and "Skip Outro" over the credits). The app cannot know
/// where an intro is, but it can see the button, so with the toggle on a
/// probe in the page clicks it the moment it appears. Wrapped (cross-origin
/// iframe) embeds are out of reach, the same as progress and auto-next.
library;

/// What a skippable button's label looks like. JS and Dart share this source
/// so the test below and the probe agree on what gets pressed.
const String kAutoSkipLabelPattern =
    r'^\s*skip\s+(intro|outro|opening|ending|recap|op|ed)\b';

/// Anything that reads as an ad. Never auto-clicked, whatever else the label
/// says: a click on an ad is a click on the owner's own ad account.
const String kAutoSkipAdPattern = r'\bads?\b|advert';

final RegExp _label = RegExp(kAutoSkipLabelPattern, caseSensitive: false);
final RegExp _ad = RegExp(kAutoSkipAdPattern, caseSensitive: false);

/// Whether a button reading [text] is one the probe would press.
bool isAutoSkipLabel(String text) {
  final t = text.trim();
  if (t.isEmpty || t.length > 40) return false;
  return _label.hasMatch(t) && !_ad.hasMatch(t);
}

/// The probe injected into a direct (non-wrapped) embed page once it loads.
///
/// Polls rather than observing mutations: the players re-render the button
/// on a timer of their own and a MutationObserver on the whole document
/// fires far more often than a 700ms tick. Clicks at most once per 3s so a
/// button that lingers after its click is not hammered. `__noonAutoSkip` is
/// the live switch; the app flips it in place when the toggle changes so the
/// page never has to reload.
String autoSkipProbeJs({required bool enabled}) => '''
  (function(){
    if (window.__noonAutoSkipTimer) { window.__noonAutoSkip = $enabled; return; }
    window.__noonAutoSkip = $enabled;
    var re = new RegExp(${_jsString(kAutoSkipLabelPattern)}, 'i');
    var ad = new RegExp(${_jsString(kAutoSkipAdPattern)}, 'i');
    var last = 0;
    window.__noonAutoSkipTimer = setInterval(function(){
      if (!window.__noonAutoSkip) return;
      var now = Date.now();
      if (now - last < 3000) return;
      var els = document.querySelectorAll('button, [role=button], a, div, span');
      for (var i = 0; i < els.length; i++) {
        var el = els[i];
        if (el.children.length > 0 && el.tagName !== 'BUTTON') continue;
        var t = (el.textContent || '').trim();
        if (!t || t.length > 40 || !re.test(t) || ad.test(t)) continue;
        var r = el.getBoundingClientRect();
        if (r.width === 0 || r.height === 0) continue;
        el.click();
        last = now;
        if (window.flutter_inappwebview) {
          window.flutter_inappwebview.callHandler('onAutoSkipped', t);
        }
        break;
      }
    }, 700);
  })();
''';

/// A JS string literal for a regex source: backslashes and quotes escaped.
String _jsString(String s) =>
    "'${s.replaceAll('\\', '\\\\').replaceAll("'", "\\'")}'";
