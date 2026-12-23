import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

/// Screen brightness and media volume, behind an interface so the player's
/// swipes can be tested without the plugins.
abstract class DeviceLevels {
  Future<double> brightness();
  Future<void> setBrightness(double v);

  /// Hands brightness back to the system / app default.
  Future<void> resetBrightness();
  Future<double> volume();
  Future<void> setVolume(double v);
}

/// The real thing, through `screen_brightness` (the same calls as the manga
/// reader) and `volume_controller`. Errors are swallowed: a phone without
/// the plugin keeps playing.
class PluginDeviceLevels implements DeviceLevels {
  const PluginDeviceLevels();

  @override
  Future<double> brightness() async {
    try {
      return await ScreenBrightness().application;
    } catch (_) {
      return 0.5;
    }
  }

  @override
  Future<void> setBrightness(double v) async {
    try {
      await ScreenBrightness().setApplicationScreenBrightness(v);
    } catch (_) {}
  }

  @override
  Future<void> resetBrightness() async {
    try {
      await ScreenBrightness().resetApplicationScreenBrightness();
    } catch (_) {}
  }

  @override
  Future<double> volume() async {
    try {
      final c = VolumeController.instance..showSystemUI = false;
      return await c.getVolume();
    } catch (_) {
      return 0.5;
    }
  }

  @override
  Future<void> setVolume(double v) async {
    try {
      final c = VolumeController.instance..showSystemUI = false;
      await c.setVolume(v);
    } catch (_) {}
  }
}
