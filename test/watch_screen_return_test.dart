import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/orientation_policy.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'support/storage_probe.dart';

const _link = '/episode/some-show-1x1/';

const _upright = ['DeviceOrientation.portraitUp'];
const _freeToTurn = [
  'DeviceOrientation.portraitUp',
  'DeviceOrientation.landscapeLeft',
  'DeviceOrientation.landscapeRight',
];
const _sideways = [
  'DeviceOrientation.landscapeLeft',
  'DeviceOrientation.landscapeRight',
];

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

class _Settings extends GetxService implements GlobalSettingsProvider {
  @override
  final RxDouble globalProgressBar = 0.0.obs;

  @override
  void saveProgressBarSoon() {}

  @override
  void saveProgressBar() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api extends GetxService implements ApiServiceProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage extends GetxService implements LocalStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ads extends GetxService implements AdsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A download service whose one episode is finished, so the watch page's
/// download bar opens the Downloads page.
class _Downloads extends GetxService implements DownloadService {
  @override
  bool get isDownloadActive => false;

  /// Set by the offline player for as long as it is open.
  @override
  String? playingKey;

  @override
  DownloadItem? itemFor(String episodeLink) => episodeLink == _link
      ? DownloadItem(
          key: 'some-show-1x1',
          animeTitle: 'Some Show',
          animeDetailUrl: '/series/some-show/',
          posterUrl: '',
          episodeTitle: 'Episode 1',
          episodeLink: _link,
          season: 1,
          episodeNumber: 1,
          resolution: '720p',
          audioName: 'Hindi',
          audioLang: 'hi',
          totalBytes: 1,
          videoSegmentCount: 1,
          audioSegmentCount: 0,
          status: DownloadStatus.done,
          createdAt: DateTime(2026),
        )
      : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The watch page gets its screen back while it is still open.
///
/// Orientation, the system bars and the wakelock are one setting each for the
/// whole app. The watch page asks for free rotation and the wakelock when it
/// opens, and two things took them away with the page still open: the embed
/// leaving its own fullscreen (it asked for the app's upright resting
/// orientation), and the offline player closing over a Downloads page that
/// was pushed over the watch page (it rests the app and drops the wakelock,
/// as the last player page should). Either way a phone could no longer be
/// turned to make the video big until the page was reopened.
///
/// What is pinned here is what the page asks the platform for, read off the
/// channels. That the device then turns is a device pass.
void main() {
  // What the app asked the platform for, in order.
  final orientations = <List<String>>[];
  final uiModes = <String>[];
  final wakelock = <bool>[];

  setUpAll(() async {
    useTempStorageDir('gs_watch_screen_return');
    await GetStorage.init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'SystemChrome.setPreferredOrientations':
          orientations.add((call.arguments as List).cast<String>());
        case 'SystemChrome.setEnabledSystemUIMode':
          uiModes.add(call.arguments as String);
      }
      return null;
    });
    messenger.setMockMessageHandler(_wakelockChannel, (data) async {
      final message = const _PigeonReader().decodeMessage(data) as List;
      wakelock.add((message.first as List).first as bool);
      return const StandardMessageCodec().encodeMessage(<Object?>[null]);
    });
  });

  setUp(() {
    Get.reset();
    Get.put<GlobalSettingsProvider>(_Settings());
    Get.put<ApiServiceProvider>(_Api());
    Get.put<LocalStorageService>(_Storage());
    Get.put<AdsService>(_Ads());
    Get.put<DownloadService>(_Downloads());
    orientations.clear();
    uiModes.clear();
    wakelock.clear();
  });

  tearDown(Get.reset);

  /// A phone: the app's resting orientation is upright only there, which is
  /// what makes "rests" and "free to turn" different answers.
  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  group('the embed leaves its own fullscreen', () {
    testWidgets('the page is free to turn again, bars showing', (tester) async {
      usePhone(tester);
      final c = WatchAnimeController();
      c.isFullscreen.value = true;

      c.onEmbedFullscreenExit();
      await tester.pump();

      expect(c.isFullscreen.value, isFalse);
      expect(uiModes, ['SystemUiMode.edgeToEdge']);
      expect(orientations, [_freeToTurn],
          reason: 'not upright only: the page is still open, and turning '
              'the phone is how its video is made big');
    });

    testWidgets('app fullscreen has the layout: nothing is asked for',
        (tester) async {
      usePhone(tester);
      final c = WatchAnimeController();
      // The auto-advance handoff: app fullscreen takes over first, then the
      // embed leaves its own.
      c.isAppFullscreen.value = true;
      c.isFullscreen.value = true;

      c.onEmbedFullscreenExit();
      await tester.pump();

      expect(c.isFullscreen.value, isFalse);
      expect(uiModes, isEmpty);
      expect(orientations, isEmpty,
          reason: 'sideways and immersive are on purpose there');
    });

    testWidgets('a page that has already closed asks for nothing',
        (tester) async {
      usePhone(tester);
      final c = WatchAnimeController();
      c.isFullscreen.value = true;
      // The page is popped with the embed still in its own fullscreen. Its
      // close rests the app; the embed's exit, or the 1.2 s fallback for one
      // that never confirmed, arrives after.
      c.onDelete();
      await tester.pump();
      expect(c.isClosed, isTrue);
      expect(orientations.last, _upright);
      final asked = orientations.length;
      final modes = uiModes.length;

      c.onEmbedFullscreenExit();
      await tester.pump();

      expect(orientations.length, asked,
          reason: 'free rotation here would leave home, lists and detail '
              'free to turn on a phone');
      expect(orientations.last, _upright);
      expect(uiModes.length, modes);
    });
  });

  group('coming back from Downloads', () {
    Future<WatchAnimeController> openDownloadsOverWatchPage(
      WidgetTester tester, {
      bool appFullscreen = false,
    }) async {
      usePhone(tester);
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: Routes.WATCH_ANIME,
        getPages: [
          GetPage(
            name: Routes.WATCH_ANIME,
            page: () => const Scaffold(body: Text('watch page')),
          ),
          GetPage(
            name: Routes.DOWNLOADS,
            page: () => const Scaffold(body: Text('downloads page')),
          ),
        ],
      ));
      // Built, not put: a page opened with no anime sends itself home from
      // onReady, and none of this needs what onInit loads.
      final c = WatchAnimeController();
      c.currentPlayingEpisode.value =
          Episode(title: 'Episode 1', episodeLink: _link);
      c.isAppFullscreen.value = appFullscreen;

      c.onDownloadBarTap();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('downloads page'), findsOneWidget);
      return c;
    }

    /// What OfflinePlayerController.onClose does when a finished download is
    /// played from Downloads and closed: it stops being the playing download,
    /// then bars back, the app's resting orientation, wakelock off.
    Future<void> offlinePlayerCloses() async {
      Get.find<DownloadService>().playingKey = null;
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await applyRestingOrientation();
      await WakelockPlus.disable();
    }

    Future<void> goBack(WidgetTester tester) async {
      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets(
        'after an offline episode, the watch page can be turned and stays '
        'awake', (tester) async {
      await openDownloadsOverWatchPage(tester);
      await offlinePlayerCloses();
      expect(orientations.last, _upright);
      expect(wakelock.last, isFalse);

      await goBack(tester);

      expect(find.text('watch page'), findsOneWidget);
      expect(orientations.last, _freeToTurn);
      expect(uiModes.last, 'SystemUiMode.edgeToEdge');
      expect(wakelock.last, isTrue);
    });

    testWidgets(
        'two quick backs: the offline player finishes closing after the '
        'watch page is back, and the page still ends up free to turn',
        (tester) async {
      await openDownloadsOverWatchPage(tester);
      // The offline player is open over Downloads, and both are left before
      // its route is disposed (its close runs after its closing transition).
      Get.find<DownloadService>().playingKey = 'some-show-1x1';
      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await offlinePlayerCloses();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('watch page'), findsOneWidget);
      expect(orientations.last, _freeToTurn);
      expect(wakelock.last, isTrue);
    });

    testWidgets(
        'an offline player that stays open elsewhere does not keep the page '
        'waiting for good', (tester) async {
      await openDownloadsOverWatchPage(tester);
      Get.find<DownloadService>().playingKey = 'another-show-1x1';
      await SystemChrome.setPreferredOrientations(
          const [DeviceOrientation.portraitUp]);

      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));

      expect(orientations.last, _freeToTurn);
      expect(wakelock.last, isTrue);
    });

    testWidgets('a page in app fullscreen comes back sideways and immersive',
        (tester) async {
      await openDownloadsOverWatchPage(tester, appFullscreen: true);
      await offlinePlayerCloses();

      await goBack(tester);

      expect(orientations.last, _sideways,
          reason: 'free rotation would let a filled player fall upright');
      expect(uiModes.last, 'SystemUiMode.immersiveSticky');
      expect(wakelock.last, isTrue);
    });

    testWidgets('a watch page that closed meanwhile asks for nothing',
        (tester) async {
      final c = await openDownloadsOverWatchPage(tester);
      // The page under Downloads goes away (its own close rests the app).
      c.onDelete();
      await tester.pump();
      expect(c.isClosed, isTrue);
      expect(orientations.last, _upright);
      final asked = orientations.length;
      final toggled = wakelock.length;

      await goBack(tester);

      expect(orientations.length, asked,
          reason: 'the rest of the app stays upright');
      expect(wakelock.length, toggled);
    });
  });
}
