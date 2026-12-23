import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Hardware volume keys as page-turn buttons (Android only).
///
/// MainActivity swallows VOLUME_UP/DOWN only while at least one claim is
/// held AND Dart is listening on the event channel; everywhere else the keys
/// change the volume as normal. Claims are counted because a chapter change
/// replaces one reader with another: the new reader claims in onInit BEFORE
/// the old one releases in onClose, and a plain on/off would let the old
/// reader switch the new one's interception off.
class VolumeKeys {
  VolumeKeys._();

  static const _method = MethodChannel('mugen/volume_keys');
  static const _events = EventChannel('mugen/volume_keys/events');

  static int _claims = 0;
  static Stream<String>? _stream;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// 'up' / 'down' presses while intercepted. Empty off Android. Broadcast;
  /// when the last listener cancels, the native sink is dropped and the keys
  /// go back to controlling the volume even if a claim leaked.
  static Stream<String> get presses {
    if (!supported) return const Stream.empty();
    return _stream ??= _events
        .receiveBroadcastStream()
        .where((e) => e is String)
        .cast<String>()
        .handleError((Object _) {});
  }

  /// Start intercepting (refcounted). Call [release] exactly once per claim.
  static void claim() {
    if (!supported) return;
    _claims++;
    if (_claims == 1) _set(true);
  }

  static void release() {
    if (!supported || _claims == 0) return;
    _claims--;
    if (_claims == 0) _set(false);
  }

  static void _set(bool on) {
    _method.invokeMethod<void>('setIntercept', on).catchError((Object _) {});
  }

  /// [VolumeKeys] as an injectable [VolumeKeySource].
  static const VolumeKeySource platform = _PlatformVolumeKeys();
}

/// What the reader needs from the volume keys; [VolumeKeys.platform] in the
/// app, a fake in tests.
abstract class VolumeKeySource {
  bool get supported;
  Stream<String> get presses;
  void claim();
  void release();
}

class _PlatformVolumeKeys implements VolumeKeySource {
  const _PlatformVolumeKeys();

  @override
  bool get supported => VolumeKeys.supported;

  @override
  Stream<String> get presses => VolumeKeys.presses;

  @override
  void claim() => VolumeKeys.claim();

  @override
  void release() => VolumeKeys.release();
}
