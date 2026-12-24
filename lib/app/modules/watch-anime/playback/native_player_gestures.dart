import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';

import 'device_levels.dart';
import 'native_playback_controller.dart';
import 'player_format.dart';

/// Which half of the player a tap landed in.
enum TapSide { left, right }

/// What a tap means once the taps before it are known.
sealed class TapDecision {
  const TapDecision();
}

/// A lone tap so far: toggles the controls unless a second tap follows.
class PendingToggle extends TapDecision {
  const PendingToggle();
}

/// Part of a double-tap streak: seek [totalSeconds] from where the streak
/// began (negative is back).
class SeekStreak extends TapDecision {
  const SeekStreak(this.totalSeconds);
  final int totalSeconds;
}

/// Turns taps into toggles and accumulating seeks: a second tap on the same
/// side within [doubleTapWindow] starts a streak of ±[step]; each further
/// same-side tap within [streakWindow] of the previous adds ±[step].
class SeekTapAccumulator {
  SeekTapAccumulator({
    this.step = 10,
    this.doubleTapWindow = const Duration(milliseconds: 300),
    this.streakWindow = const Duration(milliseconds: 700),
  });

  final int step;
  final Duration doubleTapWindow;
  final Duration streakWindow;

  TapSide? _side;
  Duration? _at;
  int? _total;

  TapDecision tap(TapSide side, Duration at) {
    final last = _at;
    final gap = last == null ? null : at - last;
    final sign = side == TapSide.left ? -1 : 1;
    if (side == _side && gap != null) {
      final total = _total;
      if (total != null && gap <= streakWindow) {
        _at = at;
        return SeekStreak(_total = total + sign * step);
      }
      if (total == null && gap <= doubleTapWindow) {
        _at = at;
        return SeekStreak(_total = sign * step);
      }
    }
    _side = side;
    _at = at;
    _total = null;
    return const PendingToggle();
  }
}

final Stopwatch _clock = Stopwatch()..start();

/// Monotonic time for tap timing.
Duration defaultPlayerGestureClock() => _clock.elapsed;

// The pills, bars and ripples here are drawn over the video: white on black
// scrims is content, and stays literal whatever the palette is.
const _kPillStyle = TextStyle(
  fontFamily: 'Mulish',
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: Colors.white,
);

const _kFade = Duration(milliseconds: 200);

/// A horizontal drag across the whole player width seeks this far.
const _kDragSpanSeconds = 90;

/// Pinch thresholds: spread past this zooms, squeeze under the other fits.
const _kZoomInScale = 1.15;
const _kZoomOutScale = 0.87;

/// Feedback pill: black 60%, radius 20, white Mulish 13/600.
class PlayerFeedbackPill extends StatelessWidget {
  const PlayerFeedbackPill(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0x99000000),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: _kPillStyle),
      );
}

/// Brightness never goes fully black (same floor as the manga reader).
const _kBrightnessFloor = 0.05;

enum _LevelKind { brightness, volume }

enum _ScaleMode { none, undecided, horizontal, vertical, pinch }

/// The touch layer under the native player's controls: tap toggles them,
/// double-taps seek ±10 s and add up, a long press holds 2×, a horizontal
/// drag seeks with a preview, and in fullscreen a pinch zooms. Locked, only
/// a tap gets through, and it only reveals the unlock button. Windowed it
/// claims no vertical drags, so the watch page still scrolls over the video.
///
/// A gesture never summons the controls: it only keeps them alive when they
/// are already [controlsVisible]. While a streak, hold, drag or pinch is
/// going on, [onActiveChanged] tells the controls to step aside.
class NativePlayerGestures extends StatefulWidget {
  const NativePlayerGestures({
    super.key,
    required this.player,
    required this.fullscreen,
    required this.onToggle,
    required this.onInteract,
    this.controlsVisible = false,
    this.onActiveChanged,
    this.clock = defaultPlayerGestureClock,
    this.levels,
  });

  final NativePlaybackController player;
  final bool fullscreen;
  final VoidCallback onToggle;
  final VoidCallback onInteract;

  /// The controls are up (the host's chrome flag).
  final bool controlsVisible;

  /// A streak, hold, drag or pinch started (true) or finished (false).
  final ValueChanged<bool>? onActiveChanged;

  /// Monotonic time for tap timing; tests pass the fake clock.
  final Duration Function() clock;

  /// Brightness and volume for the fullscreen vertical swipes.
  final DeviceLevels? levels;

  @override
  State<NativePlayerGestures> createState() => _NativePlayerGesturesState();
}

class _NativePlayerGesturesState extends State<NativePlayerGestures> {
  final _taps = SeekTapAccumulator();
  Timer? _toggleTimer;

  // Double-tap streak.
  int _streakBase = 0;
  String? _seekText;
  TapSide _seekSide = TapSide.right;
  int _ripple = 0;
  Timer? _seekPillTimer;

  // Horizontal seek (windowed drag or fullscreen one-finger pan).
  bool _seeking = false;
  int _seekFrom = 0;
  int _seekTarget = 0;
  double _dragStartX = 0;
  String? _dragText;

  // Fullscreen scale.
  _ScaleMode _mode = _ScaleMode.none;
  Offset _scaleStart = Offset.zero;
  double _lastScale = 1;

  // Vertical swipe: brightness (left half) or volume (right half).
  _LevelKind? _levelKind;
  double _level = 0;
  double? _levelStart;
  int _levelSwipe = 0;
  double _levelDy = 0;
  bool _levelShown = false;
  Timer? _levelTimer;

  /// A swipe changed brightness, so it is handed back when fullscreen ends.
  bool _brightnessChanged = false;

  // Long press.
  bool _holding = false;

  // Pinch result pill.
  String? _fitText;
  Timer? _fitPillTimer;

  /// Fingers on the player; more than one cancels any drag seek.
  int _pointers = 0;
  bool _multiTouch = false;

  /// Where the latest finger went down.
  Offset _downAt = Offset.zero;

  double _width = 1;

  /// When the latest finger went down: taps are timed press to press.
  Duration _pressAt = Duration.zero;

  bool _active = false;
  bool _disposed = false;
  StreamSubscription<bool>? _lockSub;

  NativePlaybackController get _player => widget.player;

  @override
  void initState() {
    super.initState();
    _listenLock();
    // A quality switch rebuilds this widget while still fullscreen: the
    // old one hands brightness back as it goes, so put the swipe's level
    // back once it is gone.
    final kept = _player.swipeBrightness;
    if (kept != null && widget.fullscreen) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final levels = widget.levels;
        if (_disposed || levels == null || !widget.fullscreen) return;
        _brightnessChanged = true;
        unawaited(levels.setBrightness(kept));
      });
    }
  }

  void _listenLock() {
    _lockSub?.cancel();
    _lockSub = _player.locked.listen((_) => _reset());
  }

  @override
  void didUpdateWidget(NativePlayerGestures old) {
    super.didUpdateWidget(old);
    if (!identical(old.player, widget.player)) {
      _endHold(old.player);
      _listenLock();
      _reset();
    } else if (old.fullscreen != widget.fullscreen) {
      _reset();
    }
    if (old.fullscreen && !widget.fullscreen) {
      _player.swipeBrightness = null;
      _restoreBrightness();
    }
  }

  /// Drops a drag or pinch in progress (fullscreen or lock changed under
  /// the finger), so no preview pill is left behind and nothing seeks.
  void _reset() {
    _cancelSeek();
    if (_mode == _ScaleMode.vertical) _endLevel();
    _mode = _ScaleMode.none;
    _lastScale = 1;
    _endHold(_player);
    _syncActive();
  }

  /// Keeps the controls alive only if they are already up; never brings
  /// them up mid-gesture.
  void _interact() {
    if (widget.controlsVisible) widget.onInteract();
  }

  void _syncActive() {
    final now = _seekText != null ||
        _holding ||
        _seeking ||
        _mode == _ScaleMode.pinch ||
        _mode == _ScaleMode.vertical;
    if (_disposed || now == _active) return;
    _active = now;
    final notify = widget.onActiveChanged;
    if (notify == null) return;
    // Not while a parent is building (didUpdateWidget).
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) notify(_active);
      });
    } else {
      notify(now);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _lockSub?.cancel();
    _toggleTimer?.cancel();
    _seekPillTimer?.cancel();
    _fitPillTimer?.cancel();
    _levelTimer?.cancel();
    _restoreBrightness();
    _endHold(_player);
    super.dispose();
  }

  Duration get _duration =>
      _player.player.value?.value.duration ?? Duration.zero;

  int _clamp(int seconds) => clampSeekSeconds(seconds, _duration);

  // ── Taps ─────────────────────────────────────────────────────────────────

  void _onTapUp(TapUpDetails d) {
    if (_player.locked.value) {
      // Locked: a tap brings back the unlock button and keeps it up, so a
      // double tap never shows it and hides it again.
      widget.onInteract();
      return;
    }
    final side = d.localPosition.dx < _width / 2 ? TapSide.left : TapSide.right;
    switch (_taps.tap(side, _pressAt)) {
      case PendingToggle():
        _toggleTimer?.cancel();
        _toggleTimer = Timer(_taps.doubleTapWindow, widget.onToggle);
      case SeekStreak(:final totalSeconds):
        _toggleTimer?.cancel();
        _seekStreak(side, totalSeconds);
    }
  }

  void _seekStreak(TapSide side, int total) {
    final playhead = _player.playheadSeconds;
    if (playhead == null) return;
    if (total.abs() == _taps.step) _streakBase = playhead;
    _interact();
    unawaited(_player.seekTo(_clamp(_streakBase + total)));
    _seekPillTimer?.cancel();
    setState(() {
      _seekSide = side;
      _seekText = total < 0 ? '-${-total}s' : '+${total}s';
      _ripple++;
    });
    _seekPillTimer =
        Timer(_taps.streakWindow + const Duration(milliseconds: 100), () {
      if (!mounted) return;
      setState(() => _seekText = null);
      _syncActive();
    });
    _syncActive();
  }

  // ── Long press: 2× while held ────────────────────────────────────────────

  void _onLongPressStart(LongPressStartDetails _) {
    if (_player.locked.value) return;
    _toggleTimer?.cancel();
    _holding = true;
    _interact();
    _syncActive();
    unawaited(_player.startBoost());
  }

  void _endHold(NativePlaybackController player) {
    if (!_holding) return;
    _holding = false;
    unawaited(player.endBoost());
    if (mounted) _syncActive();
  }

  // ── Horizontal seek ──────────────────────────────────────────────────────

  void _beginSeek(double x) {
    final playhead = _player.playheadSeconds;
    if (playhead == null || _duration <= Duration.zero) return;
    _seeking = true;
    _seekFrom = playhead;
    _seekTarget = playhead;
    _dragStartX = x;
    _syncActive();
  }

  void _updateSeek(double x) {
    if (!_seeking) return;
    if (_multiTouch) {
      _cancelSeek();
      return;
    }
    final moved = (x - _dragStartX) / _width * _kDragSpanSeconds;
    // Some Android 10/11 phones report a touch position that is not a number.
    if (!moved.isFinite) return;
    final delta = moved.round();
    _seekTarget = _clamp(_seekFrom + delta);
    _interact();
    setState(() => _dragText = '${formatSeekDelta(_seekTarget - _seekFrom)} / '
        '${formatPlayerTime(Duration(seconds: _seekTarget))}');
  }

  void _endSeek() {
    if (!_seeking) return;
    _seeking = false;
    if (!_multiTouch && _seekTarget != _seekFrom) {
      unawaited(_player.seekTo(_seekTarget));
    }
    setState(() => _dragText = null);
    _syncActive();
  }

  void _cancelSeek() {
    if (!_seeking && _dragText == null) return;
    _seeking = false;
    setState(() => _dragText = null);
    _syncActive();
  }

  // ── Vertical swipe: brightness / volume ─────────────────────────────────

  void _restoreBrightness() {
    if (!_brightnessChanged) return;
    _brightnessChanged = false;
    final levels = widget.levels;
    if (levels != null) unawaited(levels.resetBrightness());
  }

  Future<void> _beginLevel(double x) async {
    final levels = widget.levels;
    if (levels == null) return;
    final kind = x < _width / 2 ? _LevelKind.brightness : _LevelKind.volume;
    final swipe = ++_levelSwipe;
    _levelKind = kind;
    _levelStart = null;
    _levelDy = 0;
    double start;
    try {
      start = kind == _LevelKind.brightness
          ? await levels.brightness()
          : await levels.volume();
    } catch (_) {
      start = 0.5;
    }
    // A newer swipe took over while the level was read. A swipe that
    // already ended still applies its final distance.
    if (_disposed || swipe != _levelSwipe) return;
    _levelStart = start;
    _applyLevel();
    // Lifted before the read finished: the hide timer must still run.
    if (_mode != _ScaleMode.vertical) _endLevel();
  }

  void _applyLevel() {
    final levels = widget.levels;
    final start = _levelStart;
    final kind = _levelKind;
    if (levels == null || start == null || kind == null) return;
    final h = context.size?.height ?? 0;
    var v = (start - _levelDy / (h > 0 ? h : 1)).clamp(0.0, 1.0).toDouble();
    if (!v.isFinite) return; // the same phones, on a vertical swipe
    if (kind == _LevelKind.brightness) {
      if (v < _kBrightnessFloor) v = _kBrightnessFloor;
      _brightnessChanged = true;
      _player.swipeBrightness = v;
      unawaited(levels.setBrightness(v));
    } else {
      unawaited(levels.setVolume(v));
    }
    _interact();
    _levelTimer?.cancel();
    setState(() {
      _level = v;
      _levelShown = true;
    });
  }

  void _endLevel() {
    _levelTimer?.cancel();
    // The indicator stays up a moment after the finger lifts.
    _levelTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _levelShown = false);
    });
  }

  // ── Fullscreen: one handler for pinch, pan seek and (later) swipes ───────

  void _onScaleStart(ScaleStartDetails d) {
    _mode = _ScaleMode.undecided;
    // From where the finger went down, so the slop is not lost.
    _scaleStart = d.pointerCount == 1 ? _downAt : d.localFocalPoint;
    _lastScale = 1;
    if (d.pointerCount > 1) _mode = _ScaleMode.pinch;
    _syncActive();
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount > 1 || _mode == _ScaleMode.pinch) {
      if (_mode == _ScaleMode.horizontal) _cancelSeek();
      if (_mode == _ScaleMode.vertical) _endLevel();
      _mode = _ScaleMode.pinch;
      if (d.pointerCount > 1) _lastScale = d.scale;
      _syncActive();
      return;
    }
    if (_multiTouch) return;
    if (_mode == _ScaleMode.undecided) {
      final moved = d.localFocalPoint - _scaleStart;
      if (moved.dx.abs() <= kTouchSlop && moved.dy.abs() <= kTouchSlop) {
        return;
      }
      if (moved.dx.abs() >= moved.dy.abs()) {
        _mode = _ScaleMode.horizontal;
        _beginSeek(_scaleStart.dx);
      } else {
        _mode = _ScaleMode.vertical;
        _syncActive();
        unawaited(_beginLevel(_scaleStart.dx));
      }
    }
    if (_mode == _ScaleMode.horizontal) _updateSeek(d.localFocalPoint.dx);
    if (_mode == _ScaleMode.vertical) {
      _levelDy = d.localFocalPoint.dy - _scaleStart.dy;
      _applyLevel();
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    switch (_mode) {
      case _ScaleMode.pinch:
        _applyPinch(_lastScale);
      case _ScaleMode.horizontal:
        _endSeek();
      case _ScaleMode.vertical:
        _endLevel();
      case _ScaleMode.none:
      case _ScaleMode.undecided:
        break;
    }
    _mode = _ScaleMode.none;
    _lastScale = 1;
    _syncActive();
  }

  void _applyPinch(double scale) {
    final VideoFit next;
    if (scale >= _kZoomInScale) {
      next = VideoFit.zoom;
    } else if (scale <= _kZoomOutScale) {
      next = VideoFit.fit;
    } else {
      return;
    }
    _interact();
    _player.setFit(next);
    _fitPillTimer?.cancel();
    setState(() => _fitText = next.label);
    _fitPillTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _fitText = null);
    });
  }

  // ── Pointers ─────────────────────────────────────────────────────────────

  void _onPointerDown(PointerDownEvent e) {
    _downAt = e.localPosition;
    _pressAt = widget.clock();
    // A press inside the double-tap window may be the second tap: the
    // first one's toggle waits for its lift to decide.
    _toggleTimer?.cancel();
    _pointers++;
    if (_pointers > 1) _multiTouch = true;
  }

  /// However the finger leaves (lift or cancel), the 2× hold ends.
  void _onPointerGone(PointerEvent _) {
    if (_pointers > 0) _pointers--;
    if (_pointers > 0) return;
    _multiTouch = false;
    _endHold(_player);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth > 0 ? box.maxWidth : 1;
      return Obx(() {
        final locked = _player.locked.value;
        final boosting = _player.boosting.value;
        final windowedDrag = !locked && !widget.fullscreen;
        final scale = !locked && widget.fullscreen;
        return Listener(
          onPointerDown: _onPointerDown,
          onPointerUp: _onPointerGone,
          onPointerCancel: _onPointerGone,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onTapUp: _onTapUp,
                onLongPressStart: locked ? null : _onLongPressStart,
                onLongPressEnd: locked ? null : (_) => _endHold(_player),
                onLongPressCancel: locked ? null : () => _endHold(_player),
                onHorizontalDragStart:
                    windowedDrag ? (d) => _beginSeek(d.localPosition.dx) : null,
                onHorizontalDragUpdate: windowedDrag
                    ? (d) => _updateSeek(d.localPosition.dx)
                    : null,
                onHorizontalDragEnd: windowedDrag ? (_) => _endSeek() : null,
                onHorizontalDragCancel: windowedDrag ? _cancelSeek : null,
                onScaleStart: scale ? _onScaleStart : null,
                onScaleUpdate: scale ? _onScaleUpdate : null,
                onScaleEnd: scale ? _onScaleEnd : null,
              ),
              IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _seekFeedback(reduceMotion),
                    _boostPill(boosting && !locked),
                    _levelIndicator(),
                    Center(
                      child: _fade(
                        _dragText ?? _fitText,
                        key: _dragText != null ? 'drag' : 'fit',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });
    });
  }

  /// [text] fading in and out; the same [key] updates it in place.
  Widget _fade(String? text, {required String key}) => AnimatedSwitcher(
        duration: _kFade,
        child: text == null
            ? const SizedBox.shrink()
            : PlayerFeedbackPill(text, key: ValueKey(key)),
      );

  /// Icon, a 4x120 bar and `NN%` on the side of the swipe.
  Widget _levelIndicator() {
    final kind = _levelKind;
    final shown = _levelShown && kind != null;
    final percent = (_level * 100).round();
    final IconData icon = kind == _LevelKind.volume
        ? (percent == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded)
        : Icons.brightness_6_rounded;
    final panel = Align(
      alignment: kind == _LevelKind.volume
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: AnimatedSwitcher(
          duration: _kFade,
          child: !shown
              ? const SizedBox.shrink()
              : Container(
                  key: ValueKey(kind),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0x99000000),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: Colors.white, size: 24),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: 4,
                        height: 120,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: _level.clamp(0.0, 1.0),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('$percent%', style: _kPillStyle),
                    ],
                  ),
                ),
        ),
      ),
    );
    return widget.fullscreen ? SafeArea(child: panel) : panel;
  }

  Widget _boostPill(bool on) {
    final pill = Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: _fade(on ? '2× speed' : null, key: 'boost'),
      ),
    );
    return widget.fullscreen ? SafeArea(child: pill) : pill;
  }

  /// The `+Ns` / `-Ns` pill on the tapped side, over a ripple.
  Widget _seekFeedback(bool reduceMotion) {
    final text = _seekText;
    final isLeft = _seekSide == TapSide.left;
    return Row(
      children: [
        for (final side in TapSide.values)
          Expanded(
            child: side != _seekSide
                ? const SizedBox.shrink()
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      if (text != null)
                        TweenAnimationBuilder<double>(
                          key: ValueKey(_ripple),
                          tween: Tween(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 400),
                          builder: (context, t, _) => Opacity(
                            opacity: (1 - t) * 0.25,
                            // Reduced motion: the ripple only fades.
                            child: Transform.scale(
                              scale: reduceMotion ? 1 : 0.6 + 0.6 * t,
                              alignment: isLeft
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Center(child: _fade(text, key: 'seek')),
                    ],
                  ),
          ),
      ],
    );
  }
}
