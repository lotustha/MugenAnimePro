import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// What the phone answered when asked to confirm its own lock.
enum DeviceLockResult {
  /// The owner confirmed with fingerprint, face, PIN, pattern or password.
  success,

  /// Closed without confirming (back, a tap outside, the app left the screen).
  cancelled,

  /// The check ran and did not pass (locked out after too many tries, timed
  /// out). Worth a "try again".
  failed,

  /// No PIN, pattern or password is set on this phone.
  noLock,

  /// The phone could not ask at all, or this is not Android.
  unavailable,
}

/// The phone's own lock, used to turn 18+ mode on (Android side:
/// DeviceLockChannel.kt, channel `app/device_lock`).
///
/// Fails closed everywhere: only the literal word `success` from the native
/// side is [DeviceLockResult.success]; an unknown word, a missing handler or
/// an exception is [DeviceLockResult.unavailable].
class DeviceLock {
  DeviceLock({
    MethodChannel channel = const MethodChannel(channelName),
    bool? supported,
    this.stuckAfter = const Duration(seconds: 5),
  })  : _channel = channel,
        _supported = supported ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static const channelName = 'app/device_lock';

  static DeviceLock? _instance;

  /// The one the app uses.
  static DeviceLock get instance => _instance ??= DeviceLock();

  /// Replaces [instance] in tests; null goes back to the real channel.
  @visibleForTesting
  static set debugInstance(DeviceLock? lock) => _instance = lock;

  final MethodChannel _channel;
  final bool _supported;

  /// How long the app may sit on screen with a call unanswered before that
  /// call stops being shared with later ones. See [authenticate].
  final Duration stuckAfter;

  Completer<DeviceLockResult>? _inFlight;
  _StuckWatch? _watch;

  /// Shows the system's own confirm sheet and waits for it, however long the
  /// owner takes: no timeout while the sheet is up.
  ///
  /// A second call while one is showing gets the same answer rather than a
  /// second sheet. That ends once the app has been back on screen
  /// (`resumed`) for [stuckAfter] with no answer: the system sheet covers the
  /// app while it is up, so by then it is gone and the phone never answered.
  /// The call is then answered [DeviceLockResult.cancelled] for everyone
  /// waiting on it, so a button that shows "busy" while it waits is usable
  /// again, and the next call reaches the phone (which closes the old sheet
  /// on its side). Whatever the phone says about the dropped call later is
  /// ignored: nothing is unlocked by an answer nobody is waiting for.
  ///
  /// Call this directly, without [isDeviceSecure] first: the phone answers
  /// [DeviceLockResult.noLock] itself, and a failed pre-check would tell a
  /// viewer who has a lock to set one.
  Future<DeviceLockResult> authenticate({
    required String title,
    String? subtitle,
  }) {
    final shared = _inFlight;
    if (shared != null) return shared.future;
    final call = Completer<DeviceLockResult>();
    _inFlight = call;
    _watch = _StuckWatch(
        stuckAfter, () => _answer(call, DeviceLockResult.cancelled));
    // _authenticate never throws, so this cannot leak an unhandled error.
    unawaited(_authenticate(title, subtitle).then((r) => _answer(call, r)));
    return call.future;
  }

  /// Gives [call] its answer, once, and stops sharing it if it is still the
  /// shared one.
  void _answer(Completer<DeviceLockResult> call, DeviceLockResult result) {
    if (!call.isCompleted) call.complete(result);
    if (!identical(_inFlight, call)) return;
    _inFlight = null;
    _watch?.stop();
    _watch = null;
  }

  Future<DeviceLockResult> _authenticate(String title, String? subtitle) async {
    if (!_supported) return DeviceLockResult.unavailable;
    try {
      final word = await _channel.invokeMethod<String>('authenticate', {
        'title': title,
        if (subtitle != null) 'subtitle': subtitle,
      });
      return switch (word) {
        'success' => DeviceLockResult.success,
        'cancelled' => DeviceLockResult.cancelled,
        'failed' => DeviceLockResult.failed,
        'no_lock' => DeviceLockResult.noLock,
        _ => DeviceLockResult.unavailable,
      };
    } catch (_) {
      // MissingPluginException (a build without the handler, a test),
      // PlatformException: nothing was confirmed.
      return DeviceLockResult.unavailable;
    }
  }

  /// Whether a PIN, pattern or password is set. False when it cannot be
  /// read, so never use it to decide that a phone has no lock before asking:
  /// it is only for a second look after the viewer comes back from Settings.
  Future<bool> isDeviceSecure() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('isDeviceSecure') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the phone's security settings, where a screen lock is set.
  Future<bool> openSecuritySettings() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('openSecuritySettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Calls [onStuck] once the app has been `resumed` for [after] in one go.
///
/// The clock runs only while the app is on screen: the confirm sheet takes
/// the app to `inactive` (Android 11+) or `paused` (Android 7-10), and the
/// owner may spend a minute there.
class _StuckWatch with WidgetsBindingObserver {
  _StuckWatch(this.after, this.onStuck) {
    final WidgetsBinding binding;
    try {
      binding = WidgetsBinding.instance;
    } catch (_) {
      // No binding (a plain unit test): the call is shared until answered.
      return;
    }
    _binding = binding;
    binding.addObserver(this);
    final state = binding.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _start();
  }

  final Duration after;
  final VoidCallback onStuck;
  WidgetsBinding? _binding;
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    _timer = Timer(after, onStuck);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _binding?.removeObserver(this);
    _binding = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_binding == null) return;
    if (state == AppLifecycleState.resumed) {
      _start();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
}
