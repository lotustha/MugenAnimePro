import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/admob_ads_controller.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';

/// When the ads SDK starts.
///
/// Starting it loads the SDK and preloads two ads (a WebView each), on the
/// thread the app draws from. A viewer who is shown ads pays that once, four
/// seconds after the first frame, so the first rewarded video is ready when
/// they reach an episode. A VIP is never shown one, and must not pay it at
/// all -- unless they stop being VIP while the app is open.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_admob_warmup').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await GetStorage.init();
  });

  setUp(Get.reset);
  tearDown(Get.reset);

  /// The splash's first frame: the warm-up counts its four seconds from here.
  Future<void> firstFrame(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  group('AdmobAdsController', () {
    /// A controller whose SDK start is only counted (it never answers, so
    /// nothing goes on to load an ad).
    (AdmobAdsController, int Function()) build({required bool vip}) {
      var starts = 0;
      final c = AdmobAdsController(
        interstitialAdUnitId: 'interstitial',
        rewardedAdUnitId: 'rewarded',
        shouldWarmUp: () => !vip,
        debugStartSdk: () {
          starts++;
          return Completer<void>().future;
        },
      );
      c.onInit();
      addTearDown(c.onClose);
      return (c, () => starts);
    }

    testWidgets('shown ads: the SDK starts 4 s after the first frame, once',
        (tester) async {
      final (_, starts) = build(vip: false);
      await firstFrame(tester);
      await tester.pump(const Duration(milliseconds: 3900));
      expect(starts(), 0, reason: 'not while the splash is up');
      await tester.pump(const Duration(milliseconds: 200));
      expect(starts(), 1);
      await tester.pump(const Duration(seconds: 30));
      expect(starts(), 1);
    });

    testWidgets('a VIP: the SDK is not started at launch', (tester) async {
      final (_, starts) = build(vip: true);
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 30));
      expect(starts(), 0);
    });

    testWidgets('who is VIP is asked when the warm-up is due, not before',
        (tester) async {
      // The cache says not VIP; /user answers "VIP" two seconds in.
      var vip = false;
      var starts = 0;
      final c = AdmobAdsController(
        interstitialAdUnitId: 'interstitial',
        rewardedAdUnitId: 'rewarded',
        shouldWarmUp: () => !vip,
        debugStartSdk: () {
          starts++;
          return Completer<void>().future;
        },
      );
      c.onInit();
      addTearDown(c.onClose);
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 2));
      vip = true;
      await tester.pump(const Duration(seconds: 10));
      expect(starts, 0);
    });

    testWidgets('a VIP who asks for a rewarded ad still starts the SDK',
        (tester) async {
      // The ad paths start it themselves: skipping the warm-up can make the
      // first ad slower, never unavailable.
      final (c, starts) = build(vip: true);
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(starts(), 0);
      unawaited(c.showRewardedAd());
      await tester.pump();
      expect(starts(), 1);
    });
  });

  group('AdsService', () {
    late GlobalSettingsProvider settings;
    late int starts;

    AdsService put() {
      starts = 0;
      return Get.put(AdsService(debugStartSdk: () {
        starts++;
        return Completer<void>().future;
      }));
    }

    setUp(() async {
      await GetStorage().erase();
      settings = Get.put(GlobalSettingsProvider());
    });

    testWidgets('not VIP: the SDK is warm 4 s after the first frame',
        (tester) async {
      settings.globalShowAds.value = true;
      final ads = put();
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 4));
      expect(starts, 1);
      expect(ads.adsEnabled, isTrue);
    });

    testWidgets('VIP: the SDK is never started', (tester) async {
      settings.globalShowAds.value = false;
      final ads = put();
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 60));
      expect(starts, 0);
      expect(ads.adsEnabled, isFalse);
    });

    testWidgets('VIP that lapses while the app is open: warmed up then',
        (tester) async {
      settings.globalShowAds.value = false;
      put();
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 60));
      expect(starts, 0);

      // /user answers "no longer VIP" (or the account signs out).
      settings.globalShowAds.value = true;
      await tester.pump();
      expect(starts, 1, reason: 'ready before the first gate, not at it');

      // Idempotent: flipping back and forth starts nothing more.
      settings.globalShowAds.value = false;
      settings.globalShowAds.value = true;
      await tester.pump();
      expect(starts, 1);
    });

    testWidgets('VIP that lapses during the splash: still waits its 4 s',
        (tester) async {
      settings.globalShowAds.value = false;
      put();
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 1));
      settings.globalShowAds.value = true;
      await tester.pump();
      expect(starts, 0, reason: 'the splash must not pay for the SDK');
      await tester.pump(const Duration(seconds: 3));
      expect(starts, 1);
    });

    testWidgets('closing the service stops it following the VIP flag',
        (tester) async {
      settings.globalShowAds.value = false;
      put();
      await firstFrame(tester);
      await tester.pump(const Duration(seconds: 5));
      await Get.delete<AdsService>(force: true);
      settings.globalShowAds.value = true;
      await tester.pump();
      expect(starts, 0);
    });
  });
}
