/// What happens when an episode ends: the up-next card, and whether it plays
/// the next episode by itself after a countdown.
///
/// Free of the watch controller (which needs a webview, the ads SDK, storage
/// and a backend to exist) so the ad policy and the countdown are testable.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';

/// The card counts from here down to 1, then plays.
const int kUpNextCountdownSeconds = 10;

/// How much of the ad-free window must be left when the next EPISODE starts.
///
/// The unlock gate reads the clock itself, a moment after the countdown ends.
/// A window with a second to go would pass here and fail there, and the
/// viewer would get the unlock dialog they never asked for.
const Duration kUpNextEpisodeMargin = Duration(seconds: 5);

/// The same for a jump to the next SEASON, whose episode list is fetched
/// before anything reaches the gate.
///
/// Neither margin is what keeps the dialog away: a fetch can outlast any
/// margin. The gate itself does that ([episodeGateFor]); the margins only
/// spare the viewer a countdown that would end in a card to tap anyway.
const Duration kUpNextSeasonMargin = Duration(seconds: 60);

/// Whether starting an episode raises the unlock dialog ("watch a short video
/// or go VIP"). The one rule, used by the gate itself and by everything that
/// needs to know in advance what the gate will do.
///
/// There is no other ad on this path: the old interstitial on a re-watch is
/// gone, and `AdsService.showInterstitialAd` is silent under the same two
/// conditions (not ad-supported, or inside the ad-free window).
bool unlockPromptDue({
  required bool adsEnabled,
  required bool adFreeNow,
  required bool partyPassCovers,
}) =>
    adsEnabled && !adFreeNow && !partyPassCovers;

/// What the unlock gate does with an episode that is about to start.
enum EpisodeGate {
  /// Nothing to unlock: the episode starts.
  open,

  /// The unlock dialog. Only ever in answer to a tap.
  prompt,

  /// A start nobody tapped for met a gate that would prompt: nothing plays
  /// and nothing is asked. The up-next card goes back up, without a count.
  waitForTap,
}

/// The gate's answer for a start that was [automatic] (the up-next countdown
/// reached 0) or not (a tap, the party following its host).
///
/// The countdown asks [upNextAutoAdvances] first, but that is a forecast: the
/// gate reads the clock again later, after a season's episode list has been
/// fetched over a connection with no timeout. This is the rule that holds
/// whatever happened in between -- an automatic start never raises the
/// dialog, so no rewarded ad is ever one tap away from a viewer who did not
/// ask for anything.
EpisodeGate episodeGateFor({
  required bool promptDue,
  required bool automatic,
}) {
  if (!promptDue) return EpisodeGate.open;
  return automatic ? EpisodeGate.waitForTap : EpisodeGate.prompt;
}

/// Whether starting what the card offers is expected to raise the unlock
/// dialog, asked before the web player's own fullscreen is torn down for it
/// (the dialog is Flutter UI and cannot be seen over that layer).
///
/// For an episode the gate's own answer is known ([episodePromptDue]). For a
/// season jump the gate is only reached after the new season's episodes are
/// fetched, so the answer is the countdown's own, asked with nothing left to
/// wait ([seasonJumpCleared], from [upNextAutoAdvances]): the ad-free window
/// outlasts the fetch by the season margin and no party rule stands in the
/// way. A viewer well inside a window then stays sideways across the jump,
/// as a VIP does.
bool upNextPromptExpected({
  required bool adsEnabled,
  required bool seasonJump,
  required bool episodePromptDue,
  required bool seasonJumpCleared,
}) {
  if (!adsEnabled) return false;
  if (seasonJump) return !seasonJumpCleared;
  return episodePromptDue;
}

/// Whether the up-next card may count down and start the next episode by
/// itself. False means the card waits for a tap.
///
/// Rewarded ads stay user-initiated: the app only moves on by itself when
/// doing so shows no unlock dialog and no ad. So an ad-supported viewer
/// qualifies only inside an ad-free window that will still be open, by a
/// margin, [wait] from now -- ask with the countdown's length when the card
/// goes up and with [Duration.zero] when it reaches 0.
///
/// Watched state is deliberately not an input. A re-watch used to skip the
/// dialog and show an interstitial instead; either way it is not ad-free.
///
/// In a watch party only a host who may move the room ([hostMaySwitchEpisode])
/// advances; a member's episode follows the host, never a timer of their own.
/// The party pass is not an input either: it covers the party's own episode,
/// which is the one that just ended.
bool upNextAutoAdvances({
  required bool adsEnabled,
  required Duration adFreeLeft,
  required Duration wait,
  required bool seasonJump,
  required bool inParty,
  required bool isPartyHost,
  required bool isVip,
}) {
  if (inParty && !hostMaySwitchEpisode(isHost: isPartyHost, isVip: isVip)) {
    return false;
  }
  if (!adsEnabled) return true;
  final margin = seasonJump ? kUpNextSeasonMargin : kUpNextEpisodeMargin;
  return adFreeLeft > wait + margin;
}

/// Whether the countdown must stand still: the app is not in front, or
/// something is open over the player. It picks up where it was on return.
///
/// [route] is `Get.currentRoute`, which only page routes change. A dialog or
/// a sheet (comments, downloads, the player's settings, the rating popup) is
/// a route too, but not one GetX names, so [playerRouteOnTop] says whether
/// the player's own route is the top one: the next episode must not start
/// underneath a sheet, least of all the settings sheet of the player it would
/// dispose.
bool upNextOnHold({
  required AppLifecycleState? lifecycle,
  required String route,
  bool playerRouteOnTop = true,
}) {
  // Null until the platform's first report, which means "in front".
  if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return true;
  if (!playerRouteOnTop) return true;
  // Both pages host this player; a query string may follow the name.
  return !(route.startsWith(Routes.WATCH_ANIME) ||
      route.startsWith(Routes.PARTY_ROOM));
}

/// The card's countdown line.
String upNextCountdownText(int secondsLeft) => 'Next episode in $secondsLeft';

/// The button drawn inside the page while the web player is fullscreen, where
/// the card cannot be seen: [what] is "Episode 13" or a season name.
String upNextButtonLabel(String what, int? secondsLeft) =>
    secondsLeft == null ? '▶  $what' : '▶  $what in $secondsLeft';

/// The page's `Play` was tapped. One name for the script that calls it and
/// the webview handler that hears it.
const String kUpNextTapHandler = 'onUpNextTap';

/// The page's `Not now` was tapped.
const String kUpNextDismissHandler = 'onUpNextDismiss';

/// Takes the in-page buttons away, both at once: they share one box.
const String kUpNextInPageRemoveScript =
    "document.getElementById('noonUpNext')?.remove();";

/// Draws the card's two buttons inside the page: `Not now` and a Play button
/// reading [label].
///
/// In the web player's HTML5 fullscreen the video sits above the Flutter
/// surface, so these are the only up-next controls the viewer can reach. Play
/// alone was enough while the page never moved on by itself; with a countdown
/// running there has to be a way to call it off from here too.
String upNextInPageScript(String label) {
  // jsonEncode, not string interpolation: episode titles carry quotes and
  // apostrophes that would otherwise break out of the JS literal.
  final text = jsonEncode(label);
  return '''
(function(){
  // The fullscreen element, when there is one: a child of <body> is not
  // rendered at all while another element owns the fullscreen layer.
  var host = document.fullscreenElement || document.body;
  var old = document.getElementById('noonUpNext');
  // Already up where it can be seen: only the label changes. The countdown
  // comes through here every second, and swapping the buttons each time
  // could swallow the tap that lands on one.
  if (old && old.parentNode === host) {
    var play = old.querySelector('#noonUpNextPlay');
    if (play) { play.textContent = $text; return; }
  }
  if (old) old.remove();
  var box = document.createElement('div');
  box.id = 'noonUpNext';
  box.style.cssText = 'position:fixed;right:20px;bottom:20px;'
    + 'z-index:2147483647;display:flex;align-items:center;gap:10px';
  var send = function(handler){
    return function(e){
      e.preventDefault(); e.stopPropagation();
      box.remove();
      window.flutter_inappwebview.callHandler(handler);
    };
  };
  var no = document.createElement('button');
  no.id = 'noonUpNextCancel';
  no.textContent = 'Not now';
  no.style.cssText = 'background:rgba(0,0,0,.6);color:#fff;'
    + 'border:1px solid rgba(255,255,255,.45);border-radius:10px;'
    + 'padding:12px 16px;font:600 14px sans-serif;cursor:pointer';
  no.onclick = send('$kUpNextDismissHandler');
  var b = document.createElement('button');
  b.id = 'noonUpNextPlay';
  b.textContent = $text;
  b.style.cssText = 'background:#00BCD4;color:#000;border:0;border-radius:10px;'
    + 'padding:13px 20px;font:bold 15px sans-serif;cursor:pointer;'
    + 'box-shadow:0 2px 14px rgba(0,0,0,.55)';
  b.onclick = send('$kUpNextTapHandler');
  box.appendChild(no);
  box.appendChild(b);
  host.appendChild(box);
})();
''';
}

/// The up-next card's state: what it offers ([next]) and the seconds left
/// before that plays by itself ([secondsLeft], null while it waits for a tap).
class UpNextOffer<T> {
  UpNextOffer({
    required this.onPlay,
    required this.mayAutoPlay,
    this.onHold,
    this.onChanged,
    this.seconds = kUpNextCountdownSeconds,
  });

  /// The count reached 0 and [mayAutoPlay] still agrees. The card is already
  /// closed when this runs.
  final void Function(T next) onPlay;

  /// The policy ([upNextAutoAdvances]): may [next] start by itself `wait` from
  /// now? Asked when the card goes up, and again at 0.
  final bool Function(T next, Duration wait) mayAutoPlay;

  /// True while the count must stand still ([upNextOnHold]).
  final bool Function()? onHold;

  /// The card went up or its count changed, for whatever mirrors it.
  final void Function()? onChanged;

  /// What the count starts from.
  final int seconds;

  final next = Rxn<T>();
  final secondsLeft = RxnInt();

  Timer? _timer;

  /// Set by [dispose]. The page's webview outlives the controller by the rest
  /// of the frame, and an "ended" it reports in that gap must not put a card
  /// up -- still less start a timer that nothing is left to cancel.
  bool _disposed = false;

  /// The episode ended: offer [target], counting down when the policy allows.
  void show(T target) {
    if (_disposed) return;
    // Some players report the end twice. A count already running is left
    // alone, not given its ten seconds back.
    if (next.value != null && secondsLeft.value != null) return;
    _stop();
    next.value = target;
    if (mayAutoPlay(target, Duration(seconds: seconds))) {
      secondsLeft.value = seconds;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
    onChanged?.call();
  }

  /// Offers [target] for a tap, whatever the policy says: an automatic start
  /// was turned back at the unlock gate ([EpisodeGate.waitForTap]), and a
  /// second countdown would only walk into the same gate.
  void showTapOnly(T target) {
    if (_disposed) return;
    _stop();
    next.value = target;
    onChanged?.call();
  }

  void _tick() {
    final target = next.value;
    final left = secondsLeft.value;
    if (_disposed || target == null || left == null) {
      _stop();
      return;
    }
    // Checked every second rather than pausing the timer: a held second is
    // simply not counted, so nothing can fire while the viewer is away.
    if (onHold?.call() ?? false) return;
    if (left > 1) {
      secondsLeft.value = left - 1;
      onChanged?.call();
      return;
    }
    _stop();
    // The ad-free window can run out during the wait (ten seconds, or far
    // longer across a hold). The card then stays up and waits for a tap.
    if (!mayAutoPlay(target, Duration.zero)) {
      onChanged?.call();
      return;
    }
    next.value = null;
    onPlay(target);
  }

  /// Stops the count and leaves the card up: from here on it takes a tap.
  void waitForTap() {
    if (secondsLeft.value == null) return;
    _stop();
    onChanged?.call();
  }

  /// Closes the card and returns what it was offering: Play, Not now, and a
  /// new episode arriving on screen all end here.
  T? take() {
    _stop();
    final offered = next.value;
    next.value = null;
    return offered;
  }

  /// The player reports that it is playing again while the card is up: the
  /// viewer pressed replay, or dragged back and let it run. Only possible
  /// where the card does not cover the player, which is the web player's
  /// HTML5 fullscreen. What they are watching must not be replaced under
  /// them, so the count stops and the offer stays for a tap.
  ///
  /// A "play" can only mean that: players report "pause" before "ended", so
  /// none arrives late from the playthrough that just finished.
  void playbackResumed() => waitForTap();

  void dispose() {
    _disposed = true;
    take();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    secondsLeft.value = null;
  }
}
