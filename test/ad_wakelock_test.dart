import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/admob_ads_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

const _wakelockChannel =
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';

/// Reads the plugin's toggle message without its generated codec: a pigeon
/// class goes over the wire as a type byte from 128 up, then its fields as a
/// plain list.
class _PigeonReader extends StandardMessageCodec {
  const _PigeonReader();

  @override
  Object? readValueOfType(int type, ReadBuffer buffer) =>
      type >= 128 ? readValue(buffer) : super.readValueOfType(type, buffer);
}

/// What a rewarded ad does to the wakelock when it closes.
///
/// The wakelock is one switch for the whole app. The ad turns it on for
/// itself and used to turn it off on its way out, whatever was underneath.
/// Underneath the unlock ad is the watch page, which asks for the lock once,
/// when it opens: the episode that had just been unlocked could dim and
/// sleep.
///
/// What is pinned here is what the app asks the platform for, read off the
/// plugin's channel. That the screen then stays on is a device pass.
void main() {
  // Every toggle that reached the platform: true on, false off.
  final wakelock = <bool>[];

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(_wakelockChannel, (data) async {
      final message = const _PigeonReader().decodeMessage(data) as List;
      wakelock.add((message.first as List).first as bool);
      return const StandardMessageCodec().encodeMessage(<Object?>[null]);
    });
  });

  setUp(() {
    Get.reset();
    wakelock.clear();
  });

  tearDown(Get.reset);

  AdmobAdsController ads() => AdmobAdsController(
        interstitialAdUnitId: 'interstitial',
        rewardedAdUnitId: 'rewarded',
      );

  /// The app with [route] on top.
  Future<void> open(WidgetTester tester, String route) async {
    await tester.pumpWidget(GetMaterialApp(
      initialRoute: route,
      getPages: [
        for (final name in [
          Routes.HOME_SCREEN,
          Routes.DOWNLOADS,
          Routes.WATCH_ANIME,
          Routes.PARTY_ROOM,
          Routes.OFFLINE_PLAYER,
        ])
          GetPage(name: name, page: () => Scaffold(body: Text(name))),
      ],
    ));
    await tester.pump();
    expect(Get.currentRoute, route);
  }

  Future<void> adCloses(WidgetTester tester) async {
    ads().releaseAdWakelock();
    await tester.pump();
  }

  for (final route in [
    Routes.WATCH_ANIME,
    Routes.PARTY_ROOM,
    Routes.OFFLINE_PLAYER,
  ]) {
    testWidgets('over $route: the wakelock is left on', (tester) async {
      await open(tester, route);

      await adCloses(tester);

      expect(wakelock, isEmpty,
          reason: 'the page asked for it once, when it opened');
    });
  }

  testWidgets('with no player page open: the wakelock is given up',
      (tester) async {
    await open(tester, Routes.HOME_SCREEN);

    await adCloses(tester);

    expect(wakelock, [false]);
  });

  testWidgets('over Downloads with a watch page open underneath: left on',
      (tester) async {
    await open(tester, Routes.DOWNLOADS);
    // As WatchAnimeBinding leaves it for as long as the watch page is open.
    // Never built here: only whether it is registered is asked.
    Get.lazyPut<WatchAnimeController>(
        () => throw StateError('not built in this test'));

    await adCloses(tester);

    expect(wakelock, isEmpty);
  });

  testWidgets('once that watch page has closed: given up', (tester) async {
    await open(tester, Routes.DOWNLOADS);
    Get.lazyPut<WatchAnimeController>(
        () => throw StateError('not built in this test'));
    Get.delete<WatchAnimeController>(force: true);

    await adCloses(tester);

    expect(wakelock, [false]);
  });
}
