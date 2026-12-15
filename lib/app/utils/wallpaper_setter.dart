import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';

/// Which of the phone's wallpapers a picture is set as. The names are what
/// goes over the channel and into the pending marker.
enum WallpaperTarget { home, lock, both }

/// The second line of the notice shown when the app comes back after a
/// wallpaper was set (`wallpaper_set_resume.dart`).
String wallpaperSetNoticeBody(WallpaperTarget t) => switch (t) {
      WallpaperTarget.home => 'Home screen',
      WallpaperTarget.lock => 'Lock screen',
      WallpaperTarget.both => 'Home and lock screen',
    };

/// The line under the picture when the preview itself hears the answer.
String wallpaperSetCaption(WallpaperTarget t) => switch (t) {
      WallpaperTarget.home => 'Wallpaper set on your home screen.',
      WallpaperTarget.lock => 'Wallpaper set on your lock screen.',
      WallpaperTarget.both => 'Wallpaper set on your home and lock screen.',
    };

/// Dart side of the channel to Android's `WallpaperManager`
/// (`MainActivity.kt`). Android only: there is no such thing to set on the
/// other platforms.
///
/// Neither call throws. A build without the Kotlin side, a device with no
/// wallpaper service and a platform that answers something else are all a
/// plain `false`.
class WallpaperSetter {
  const WallpaperSetter();

  static const MethodChannel channel =
      MethodChannel('com.surajanime.watch/wallpaper');

  /// The device has wallpapers and lets this user change them. Off Android
  /// the channel is not asked.
  Future<bool> isSupported() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await channel.invokeMethod<bool>('isSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Sets the picture in the file at [path] as the wallpaper of [target].
  /// The file is read where it is. True when Android took it.
  Future<bool> setImage(String path, WallpaperTarget target) async {
    try {
      return await channel.invokeMethod<bool>('setImage',
              <String, String>{'path': path, 'target': target.name}) ??
          false;
    } catch (_) {
      // PlatformException (Android refused, the file is gone), no handler
      // on the other side, or an answer that is not a bool.
      return false;
    }
  }
}

/// A note in the app's box that a wallpaper is being set right now.
///
/// Android 12 and later may restart the app when the wallpaper changes, and
/// the preview that asked never hears the answer then. The preview writes
/// this just before it calls Android and clears it when the call comes
/// back; an app that starts and still finds a fresh one knows the wallpaper
/// was set and says so (`resumeAfterWallpaperSet`).
abstract final class WallpaperSetMarker {
  static const key = 'wallpaper_set_pending_v1';

  /// Older than this it is not about the start that finds it.
  static const maxAge = Duration(minutes: 2);

  /// How long the marker stays after Android has taken the picture. Android
  /// 12 and later re-theme then, which can restart the app a moment after
  /// the call has answered.
  static const settleAfter = Duration(seconds: 10);

  /// Writes the marker and answers its `at`, which names it for
  /// [clearIfWrittenAt].
  static int write(GetStorage box, WallpaperTarget t, {DateTime? now}) {
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    // In memory at once; the file follows.
    unawaited(_quietly(
        box.write(key, <String, dynamic>{'target': t.name, 'at': at})));
    return at;
  }

  static void clear(GetStorage box) => unawaited(_quietly(box.remove(key)));

  /// Removes the marker that [write] answered [at] for, and no later one: a
  /// wallpaper set again since then has its own marker and its own wait.
  static void clearIfWrittenAt(GetStorage box, int at) {
    try {
      final Object? raw = box.read<dynamic>(key);
      if (raw is Map && raw['at'] == at) clear(box);
    } catch (_) {
      // A box that cannot be read holds nothing to remove.
    }
  }

  /// The target of a marker that is well-formed and younger than [maxAge],
  /// else null. Whatever is stored is removed: a marker is read once.
  static WallpaperTarget? take(GetStorage box, {DateTime? now}) {
    try {
      final Object? raw = box.read<dynamic>(key);
      if (raw == null) return null;
      clear(box);
      if (raw is! Map) return null;
      final name = raw['target'];
      final at = raw['at'];
      if (name is! String || at is! num || !at.isFinite) return null;
      final target =
          WallpaperTarget.values.where((t) => t.name == name).firstOrNull;
      if (target == null) return null;
      final age = (now ?? DateTime.now()).millisecondsSinceEpoch - at.toInt();
      // Written by a clock far ahead of this one: not believed either.
      return age.abs() < maxAge.inMilliseconds ? target : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _quietly(Future<void> saved) async {
    try {
      await saved;
    } catch (_) {
      // The box could not be written to disk. In memory it is as asked.
    }
  }
}
