import 'dart:async';

import 'package:flutter/widgets.dart';

/// How long after the app is back on screen an earned reward waits for the
/// ad's own "closed" before it is given without it.
const Duration kRewardedCloseGrace = Duration(seconds: 1);

/// One showing of a rewarded ad: whether it paid, answered when it is GONE.
///
/// The reward is earned while the ad is still on screen (a countdown ends, a
/// second ad may follow), so answering then started the episode behind it and
/// the viewer came back to a video already well under way.
///
/// If the ad's "closed" never arrives, the app coming back to the foreground
/// stands in for it, so a viewer who earned the reward is never left waiting.
class RewardedAdSession {
  RewardedAdSession() {
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  late final AppLifecycleListener _lifecycle;
  final _result = Completer<bool>();
  Timer? _grace;
  bool _earned = false;

  /// True once the reward was earned and the ad is off the screen; false when
  /// it was closed early or could not be shown.
  Future<bool> get result => _result.future;

  void earned() => _earned = true;

  /// The ad was closed, or failed: with a reward already earned it still pays.
  void closed() {
    if (_result.isCompleted) return;
    _grace?.cancel();
    _lifecycle.dispose();
    _result.complete(_earned);
  }

  void _onResume() {
    if (!_earned) return;
    _grace?.cancel();
    _grace = Timer(kRewardedCloseGrace, closed);
  }
}
