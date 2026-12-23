import 'package:get/get.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/main.dart';
import 'package:get_storage/get_storage.dart';

import '../../../routes/app_pages.dart';

class SplashController extends GetxController {
  final GetStorage _storage = GetStorage();

  /// Long enough for the name and the loading line to arrive (the entry
  /// takes 0.9 s), short enough that a returning viewer is not kept waiting.
  static const Duration _minDisplay = Duration(milliseconds: 1500);

  /// How long the splash will wait for a first-launch server config before
  /// opening anyway.
  static const Duration _configCeiling = Duration(seconds: 6);

  /// How long the splash waits for the online/offline decision. It starts
  /// with the app, so inside the splash's own minimum it is normally long
  /// done; the ceiling only matters on a network that answers nothing.
  static const Duration _offlineCeiling = Duration(seconds: 3);

  @override
  void onReady() {
    super.onReady();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    // No Play update check here any more. It ran during the splash delay, and
    // on a device where Play could not serve the request it handed the screen
    // to Play, which drew "Something went wrong -- check that Google Play is
    // enabled on your device" over the splash with no way past it. That dialog
    // is Play's own UI, not an exception, so nothing here could catch or
    // dismiss it. Play's background auto-update moves people forward instead.
    //
    // Both waits happen while the splash is on screen and animating, which is
    // the whole point: this is a visible load, not a frozen process.
    //
    // The config wait is capped. Past a few seconds the honest thing is to open
    // the app degraded — the home screen handles an empty config, and
    // ApiServiceProvider picks the config up as soon as it lands — rather than
    // hold someone on a splash for half a minute.
    await Future.wait([
      Future.delayed(_minDisplay),
      serverConfigReady
          .timeout(_configCeiling, onTimeout: () => false)
          .catchError((Object _) => false),
      // Decided here, while the splash draws, so the home opens straight
      // into the right screen -- offline with no internet -- and the online
      // home never starts loading only to fail.
      OfflineModeService.maybe?.ready
              .timeout(_offlineCeiling, onTimeout: () {})
              .catchError((Object _) {}) ??
          Future<void>.value(),
    ]);

    final String next = _storage.read('onboardingCompleted') == true
        ? _storage.read('isLogin') == true
            ? AppPages.INITIAL
            : Routes.LOGIN
        : Routes.ONBOARDING;

    Get.offAllNamed(next, predicate: (_) => false);
  }
}
