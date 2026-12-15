import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';

/// A VIP purchase must actually silence ads.
///
/// `AdsService._showAds` used to read only `ServerConfig.showAds` — the global
/// kill switch cached from the Firestore `surajAnime/appConfig` doc. The
/// *per-user* pro flag is `GlobalSettingsProvider.globalShowAds`, which the
/// backend derives from `proUntil` and returns on `GET /user`. Because the ad
/// gate never consulted it, a paying VIP subscriber still got "Unlock this
/// episode — watch a short video".
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // GetStorage needs a documents directory; keep it out of the repo.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_test').path,
    );
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
  });

  test('adsEnabled is false for a pro user', () {
    final settings = Get.put(GlobalSettingsProvider());
    settings.globalShowAds.value = false;

    expect(AdsService().adsEnabled, isFalse,
        reason: 'a VIP subscriber must not be asked to watch an ad');
  });

  test('adsEnabled is true for a non-pro user', () {
    final settings = Get.put(GlobalSettingsProvider());
    settings.globalShowAds.value = true;

    expect(AdsService().adsEnabled, isTrue);
  });

  test('adsEnabled is true when no settings provider is registered', () {
    expect(AdsService().adsEnabled, isTrue,
        reason: 'must not crash before GlobalSettingsProvider is put into Get');
  });
}
