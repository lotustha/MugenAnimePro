import 'dart:async';

import 'package:flutter/foundation.dart';

/// The promo's countdown: whole seconds, ticked by a one-second timer (not an
/// animation loop), paused while the app is in the background, and paying
/// [onComplete] exactly once. A countdown disposed early never pays.
class HouseCountdown {
  HouseCountdown({required int seconds, required this.onComplete})
      : remaining = ValueNotifier<int>(seconds < 1 ? 1 : seconds);

  final VoidCallback onComplete;
  final ValueNotifier<int> remaining;

  Timer? _timer;
  bool _paused = false;
  bool _disposed = false;
  bool _done = false;

  bool get done => _done;
  bool get running => _timer != null;

  void start() {
    if (_disposed || _done || _timer != null) return;
    _paused = false;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (_disposed || _paused || _done) return;
    final left = remaining.value - 1;
    remaining.value = left < 0 ? 0 : left;
    if (left <= 0) {
      _done = true;
      _timer?.cancel();
      _timer = null;
      onComplete();
    }
  }

  /// The app went to the background: the promo must be on screen to count.
  void pause() {
    if (_done || _disposed) return;
    _paused = true;
    _timer?.cancel();
    _timer = null;
  }

  void resume() {
    if (_done || _disposed || !_paused) return;
    _paused = false;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    remaining.dispose();
  }
}

/// Seconds the promo must run: [minSeconds], or a shorter video's own
/// length. Never less than one.
int houseCountdownSeconds({required int minSeconds, int? videoSeconds}) {
  var s = minSeconds;
  if (videoSeconds != null && videoSeconds > 0 && videoSeconds < s) {
    s = videoSeconds;
  }
  return s < 1 ? 1 : s;
}
