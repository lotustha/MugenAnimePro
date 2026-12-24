import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';

import 'support/storage_probe.dart';

// The watch page's own 18+ checks. Every opener refuses a locked title
// before the page is built; these are what holds when one did not.

const _path = '/series/overflow/';

Anime _anime({bool isAdult = false, String title = 'Overflow'}) => Anime(
      title: title,
      japaneseTitle: '',
      imageUrl: '',
      watchUrl: '/watch/${title.toLowerCase()}',
      ageRating: '',
      quality: '',
      subbedEpisodes: 0,
      dubbedEpisodes: 0,
      totalEpisodes: 8,
      type: 'TV',
      duration: '24m',
      status: '',
      aired: '',
      premiered: '',
      malScore: 0,
      genres: const [],
      studio: '',
      producers: const [],
      synopsis: '',
      shareCount: 0,
      watch2getherUrl: '',
      isAdult: isAdult,
    );

SmallAnimeDetail _short({String title = 'Overflow', String url = _path}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: url,
      subCount: 0,
      source: 'hindi',
    );

class _Settings extends GetxService implements GlobalSettingsProvider {
  @override
  final RxDouble globalProgressBar = 0.0.obs;

  /// Every title handed over to become the continue-watching tile.
  final published = <String>[];

  @override
  loadShortAnimeDetail(SmallAnimeDetail value) =>
      published.add('short:${value.title}');

  @override
  loadMainAnime(Anime value) => published.add('main:${value.title}');

  @override
  void saveProgressBarSoon() {}

  @override
  loadAnimeEpisode(Episode value) =>
      published.add('episode:${value.title}');

  @override
  void saveProgressBar() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api extends GetxService implements ApiServiceProvider {
  @override
  Future<Episode?> nextReleaseDate(String? title) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage extends GetxService implements LocalStorageService {
  @override
  List<Episode> getThisAnimeWatchedEpisodeList(SmallAnimeDetail a) => const [];

  @override
  Season? getSelectedSeason(SmallAnimeDetail a) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The ads: nothing may be asked of them here. Whatever is asked is written
/// down, and throws.
class _Ads extends GetxService implements AdsService {
  final asked = <Symbol>[];

  /// A VIP is asked for nothing before an episode starts.
  bool vip = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (vip && invocation.memberName == #adsEnabled) return false;
    if (vip && invocation.memberName == #adFreeNow) return true;
    asked.add(invocation.memberName);
    return super.noSuchMethod(invocation);
  }
}

class _Downloads extends GetxService implements DownloadService {
  @override
  bool get isDownloadActive => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QuietCast implements CastPlatform {
  final _events = StreamController<Map>.broadcast();
  @override
  Stream<Map> get events => _events.stream;
  @override
  Future<bool> init() async => true;
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

/// A catalogue that answers every title's details with [answer] and has no
/// episodes, and counts what it was asked.
class _Source implements CatalogueSource {
  _Source(this.answer);
  Anime Function(String id) answer;
  final asked = <String>[];
  final episodesAsked = <String>[];

  /// When set, an episode list is these, and only once it completes: the
  /// round trip a page can be closed during.
  Completer<List<Episode>>? episodesHeld;

  @override
  CatalogueId get id => CatalogueId.hindi;

  @override
  Future<AnimeDetailBundle> details(String id) async {
    asked.add(id);
    return AnimeDetailBundle(
        anime: answer(id), seasons: const [], recommended: const []);
  }

  @override
  Future<List<Episode>> episodes(String ref) async {
    episodesAsked.add(ref);
    final held = episodesHeld;
    return held == null ? const [] : await held.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Catalogue extends Catalogue {
  _Catalogue(this.source);
  final CatalogueSource source;

  @override
  // The real one builds its sources from the server config.
  // ignore: must_call_super
  void onInit() {}

  @override
  CatalogueSource sourceById(CatalogueId id) => source;
}

/// A native player that is playing, and writes down what it is told.
class _Native implements NativePlaybackController {
  final log = <String>[];

  @override
  bool get paused => log.contains('pause');

  @override
  Future<void> pause() async => log.add('pause');

  @override
  Future<void> dispose() async => log.add('dispose');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The web player's handle, counting the times it was told to pause.
class _Web implements InAppWebViewController {
  int pauses = 0;

  @override
  Future<void> pause() async => pauses++;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<dynamic>.value();
}

/// The watch route's page for these tests: the controller with no player
/// under it.
class _WatchPage extends StatefulWidget {
  const _WatchPage();

  @override
  State<_WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<_WatchPage> {
  @override
  void initState() {
    super.initState();
    Get.put(WatchAnimeController());
  }

  @override
  void dispose() {
    Get.delete<WatchAnimeController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The route is handed over the way the real view does it.
    return OwnRoute(
      onRoute: Get.find<WatchAnimeController>().attachRoute,
      child: const Scaffold(body: Text('watch page')),
    );
  }
}

void main() {
  late _Settings settings;
  late _Source source;
  late _Ads ads;
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;
  late List<(String, VoidCallback?)> notices;

  setUpAll(() async {
    useTempStorageDir('gs_adult_watch');
    await GetStorage.init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // The page takes the wakelock and the orientation in onInit and gives
    // them back in onClose; neither has a platform side in a test.
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async {
      return null;
    });
    for (final call in const ['toggle', 'isEnabled']) {
      messenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.$call',
        (_) async =>
            const StandardMessageCodec().encodeMessage(<Object?>[null]),
      );
    }
  });

  setUp(() {
    Get.reset();
    settings = Get.put<GlobalSettingsProvider>(_Settings()) as _Settings;
    Get.put<ApiServiceProvider>(_Api());
    Get.put<LocalStorageService>(_Storage());
    ads = Get.put<AdsService>(_Ads()) as _Ads;
    Get.put<DownloadService>(_Downloads());
    Get.put(CastService(platform: _QuietCast()), permanent: true);
    source = _Source((id) => _anime());
    Get.put<Catalogue>(_Catalogue(source));

    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
    notices = [];
    adultLockedNoticeOverride = (message, then) => notices.add((message, then));
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    adultLockedNoticeOverride = null;
    Get.reset();
  });

  group('the backstop when the page opens', () {
    Future<void> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/',
              page: () => const Scaffold(body: Text('home page'))),
          GetPage(name: Routes.WATCH_ANIME, page: () => const _WatchPage()),
        ],
      ));
      await tester.pump();
    }

    Future<void> open(WidgetTester tester, Anime anime) async {
      unawaited(
          Get.toNamed<void>(Routes.WATCH_ANIME, arguments: [_short(), anime]));
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
    }

    testWidgets(
        'an 18+ title with the mode off: the page closes itself, nothing '
        'of it is published and the viewer is told', (tester) async {
      await pumpApp(tester);
      await open(tester, _anime(isAdult: true));

      expect(find.text('watch page'), findsNothing);
      expect(find.text('home page'), findsOneWidget);
      expect(Get.isRegistered<WatchAnimeController>(), isFalse);
      expect(settings.published, isEmpty,
          reason: 'it must not become the continue-watching tile');
      expect(source.episodesAsked, isEmpty, reason: 'no episode list either');
      expect(notices.single.$1, kAdultLockedNoticeMessage);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a title on the known list is turned away the same',
        (tester) async {
      titles.mark(_path, adult: true);
      await pumpApp(tester);
      await open(tester, _anime());

      expect(find.text('home page'), findsOneWidget);
      expect(find.text('watch page'), findsNothing);
      expect(settings.published, isEmpty);
      expect(notices, hasLength(1));
    });

    testWidgets('with the mode on the page opens, and publishes nothing yet',
        (tester) async {
      mode.setEnabled(true);
      await pumpApp(tester);
      unawaited(Get.toNamed<void>(Routes.WATCH_ANIME,
          arguments: [_short(), _anime(isAdult: true)]));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('watch page'), findsOneWidget);
      expect(settings.published, isEmpty,
          reason: 'opening the page is not watching it: the tile keeps the '
              'title and episode it had until one starts here');
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('an ordinary title opens as before', (tester) async {
      await pumpApp(tester);
      unawaited(Get.toNamed<void>(Routes.WATCH_ANIME,
          arguments: [_short(), _anime()]));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('watch page'), findsOneWidget);
      expect(settings.published, isEmpty,
          reason: 'opening the page is not watching it: the tile keeps the '
              'title and episode it had until one starts here');
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });
  });

  testWidgets(
      'the continue-watching tile gets the title and the episode together, '
      'when the episode starts', (tester) async {
    ads.vip = true;
    final held = Completer<List<Episode>>();
    source.episodesHeld = held;
    await tester.pumpWidget(GetMaterialApp(
      initialRoute: '/',
      getPages: [
        GetPage(name: '/', page: () => const Scaffold(body: Text('home'))),
        GetPage(name: Routes.WATCH_ANIME, page: () => const _WatchPage()),
      ],
    ));
    unawaited(Get.toNamed<void>(Routes.WATCH_ANIME, arguments: [
      _short(),
      _anime()..seasonList = [Season(season: '1', link: '/s1')],
    ]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.published, isEmpty);

    held.complete([
      Episode(
          id: 1,
          order: 1,
          title: 'First',
          episodeLink: '/episode/overflow-1x1/'),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.published,
        ['short:Overflow', 'main:Overflow', 'episode:First']);

    Get.key.currentState!.pop();
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
  });

  group('the title becomes known as 18+ while its page is open', () {
    Future<void> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/',
              page: () => const Scaffold(body: Text('home page'))),
          GetPage(name: Routes.WATCH_ANIME, page: () => const _WatchPage()),
        ],
      ));
      await tester.pump();
    }

    Future<void> open(WidgetTester tester) async {
      await pumpApp(tester);
      unawaited(Get.toNamed<void>(Routes.WATCH_ANIME,
          arguments: [_short(), _anime()]));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('watch page'), findsOneWidget);
    }

    testWidgets(
        'the backend\'s list lands after the page opened: the page closes '
        'and the viewer is offered Unlock, once', (tester) async {
      await open(tester);

      titles.mark(_path, adult: true);
      // A second report of the same lock (a comment call refused for it).
      titles.mark('/series/another-one/', adult: true);
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isFalse);
      expect(find.text('watch page'), findsNothing);
      expect(find.text('home page'), findsOneWidget);
      expect(notices, hasLength(1));
      expect(notices.single.$1, kAdultLockedNoticeMessage);
      expect(tester.takeException(), isNull);
    });

    /// Opens the page on a title whose episode list has not answered yet;
    /// [episodes] answers it. With [seasons] the list is its first
    /// season's, without it the title's own.
    Future<WatchAnimeController> openWhileEpisodesLoad(
      WidgetTester tester,
      Completer<List<Episode>> episodes, {
      required bool seasons,
    }) async {
      source.episodesHeld = episodes;
      await pumpApp(tester);
      unawaited(Get.toNamed<void>(Routes.WATCH_ANIME, arguments: [
        _short(),
        _anime()
          ..seasonList = [if (seasons) Season(season: '1', link: '/s1')],
      ]));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('watch page'), findsOneWidget);
      expect(source.episodesAsked, hasLength(1));
      return Get.find<WatchAnimeController>();
    }

    final firstEpisode =
        Episode(id: 1, order: 1, episodeLink: '/episode/overflow-1x1/');

    for (final seasons in [true, false]) {
      final list = seasons ? "the season's episodes" : "the title's episodes";

      testWidgets(
          '$list answering after the page was closed start nothing, and '
          'the viewer is not told a second time', (tester) async {
        final episodes = Completer<List<Episode>>();
        final c =
            await openWhileEpisodesLoad(tester, episodes, seasons: seasons);

        titles.mark(_path, adult: true);
        expect(notices, hasLength(1));
        episodes.complete([firstEpisode]);
        await tester.pumpAndSettle();

        expect(Get.isRegistered<WatchAnimeController>(), isFalse);
        expect(notices, hasLength(1),
            reason: 'a second notice would offer to start an episode on a '
                'page that is gone');
        expect(c.currentPlayingEpisode.value, isNull);
        expect(ads.asked, isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          '$list answering after the viewer unlocked from the notice: the '
          'closed page still starts nothing, and no ad is shown for it',
          (tester) async {
        final episodes = Completer<List<Episode>>();
        final c =
            await openWhileEpisodesLoad(tester, episodes, seasons: seasons);

        titles.mark(_path, adult: true);
        // The viewer takes Unlock on the notice and the phone confirms.
        mode.setEnabled(true);
        episodes.complete([firstEpisode]);
        await tester.pumpAndSettle();

        expect(Get.isRegistered<WatchAnimeController>(), isFalse);
        expect(c.currentPlayingEpisode.value, isNull);
        expect(ads.asked, isEmpty,
            reason: 'an ad for a page the viewer is no longer on');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('with the mode on the page stays', (tester) async {
      mode.setEnabled(true);
      await open(tester);
      titles.mark(_path, adult: true);
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isTrue);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('another title becoming known closes nothing',
        (tester) async {
      await open(tester);
      titles.mark('/series/another-one/', adult: true);
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isTrue);
      expect(find.text('watch page'), findsOneWidget);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });
  });

  group('18+ mode turned off while the page is open', () {
    Future<void> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/',
              page: () => const Scaffold(body: Text('home page'))),
          GetPage(name: Routes.WATCH_ANIME, page: () => const _WatchPage()),
          GetPage(
              name: Routes.SETTINGS,
              page: () => const Scaffold(body: Text('settings page'))),
        ],
      ));
      await tester.pump();
    }

    /// Opens the watch page on [anime] with the mode on, then Settings
    /// over it: where the switch that turns the mode off lives.
    Future<void> watchThenSettings(WidgetTester tester, Anime anime) async {
      mode.setEnabled(true);
      await pumpApp(tester);
      unawaited(
          Get.toNamed<void>(Routes.WATCH_ANIME, arguments: [_short(), anime]));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('watch page'), findsOneWidget);
      unawaited(Get.toNamed<void>(Routes.SETTINGS));
      await tester.pumpAndSettle();
      expect(find.text('settings page'), findsOneWidget);
      expect(Get.isRegistered<WatchAnimeController>(), isTrue);
    }

    testWidgets(
        'an 18+ title: its page is taken out from under Settings, which '
        'stays, and no "locked" notice is added', (tester) async {
      await watchThenSettings(tester, _anime(isAdult: true));

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isFalse,
          reason: 'the page and whatever it played are gone');
      expect(find.text('settings page'), findsOneWidget);
      expect(notices, isEmpty);
      expect(tester.takeException(), isNull);

      // Back from Settings lands on what was under the watch page.
      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('home page'), findsOneWidget);
      expect(find.text('watch page'), findsNothing);
    });

    testWidgets(
        'what is playing is told to stop before the page goes: the native '
        'player and the web view both', (tester) async {
      await watchThenSettings(tester, _anime(isAdult: true));
      final c = Get.find<WatchAnimeController>();
      final native = _Native();
      final web = _Web();
      c.nativePlayer.value = native;
      c.webViewController = web;

      mode.turnOff();
      expect(native.log.first, 'pause',
          reason: 'paused at once, not when the page is torn down');
      expect(web.pauses, 1);
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isFalse);
      expect(native.log, ['pause', 'dispose']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an ordinary title\'s players are left alone', (tester) async {
      await watchThenSettings(tester, _anime());
      final c = Get.find<WatchAnimeController>();
      final native = _Native();
      final web = _Web();
      c.nativePlayer.value = native;
      c.webViewController = web;

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(native.log, isEmpty);
      expect(web.pauses, 0);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('a title on the known list closes the same', (tester) async {
      titles.mark(_path, adult: true);
      await watchThenSettings(tester, _anime());

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isFalse);
      expect(find.text('settings page'), findsOneWidget);
      expect(notices, isEmpty);
    });

    testWidgets('an ordinary title keeps playing', (tester) async {
      await watchThenSettings(tester, _anime());

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isTrue);
      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('watch page'), findsOneWidget);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('the mode coming on closes nothing', (tester) async {
      await watchThenSettings(tester, _anime(isAdult: true));
      // Off and on again from a page with no watch page under it would be
      // the usual way; here only "on" is sent.
      mode.enabled.refresh();
      await tester.pumpAndSettle();
      expect(Get.isRegistered<WatchAnimeController>(), isTrue);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    test(
        'a cast that ended because the mode went off is not carried on '
        'on the phone', () async {
      mode.setEnabled(true);
      final c = WatchAnimeController()
        ..shortAnimeDetail = _short()
        ..mainAnime = _anime(isAdult: true);
      // With the mode on, a cast that ends hands its position back.
      c.castSessionEnded(const Duration(minutes: 1));
      expect(c.playheadSecondsRx.value, 60);

      mode.turnOff();
      c.castSessionEnded(const Duration(minutes: 3));
      await pumpEventQueue();
      expect(c.playheadSecondsRx.value, 60, reason: 'nothing was picked up');
    });
  });

  group('starting an episode', () {
    WatchAnimeController onTitle(Anime anime) => WatchAnimeController()
      ..shortAnimeDetail = _short()
      ..mainAnime = anime;

    final episode =
        Episode(id: 2, order: 2, episodeLink: '/episode/overflow-1x2/');

    test('a locked title starts nothing and asks no server', () async {
      final c = onTitle(_anime(isAdult: true));
      // The fake API throws on any call it was not given: reaching the
      // servers would fail this test.
      await c.getEpisodeInfo(episode: episode);
      expect(notices, hasLength(1));
      expect(c.currentPlayingEpisode.value, isNull);
      expect(c.currentPlayingEpisodeVideoSource.value, isNull);
      expect(settings.published, isEmpty);
    });

    test('"Try again" on a locked title is refused the same way', () async {
      final c = onTitle(_anime(isAdult: true));
      c.currentPlayingEpisode.value = episode;
      await c.retryEpisode();
      expect(notices, hasLength(1));
      expect(notices.single.$2, isNotNull,
          reason: 'unlocking starts the episode that was refused');
      expect(c.currentPlayingEpisodeVideoSource.value, isNull);
    });

    test('a title on the known list is refused too', () async {
      titles.mark(_path, adult: true);
      final c = onTitle(_anime());
      await c.getEpisodeInfo(episode: episode);
      expect(notices, hasLength(1));
      expect(c.currentPlayingEpisode.value, isNull);
    });

    test(
        'a page already turned away for the lock is not explained again by '
        'a start that comes after', () async {
      final c = onTitle(_anime(isAdult: true));
      c.onReady();
      expect(notices, hasLength(1), reason: 'turned away at the door');

      c.currentPlayingEpisode.value = episode;
      await c.retryEpisode();
      await c.getEpisodeInfo(episode: episode);
      expect(notices, hasLength(1));
    });

    test(
        'Unlock on a notice whose page was since turned away starts '
        'nothing on it', () async {
      final c = onTitle(_anime(isAdult: true));
      c.currentPlayingEpisode.value = episode;
      await c.retryEpisode();
      final unlocked = notices.single.$2!;

      c.onReady();
      mode.setEnabled(true);
      unlocked();
      await pumpEventQueue();
      expect(ads.asked, isEmpty);
      expect(c.currentPlayingEpisodeVideoSource.value, isNull);
    });
  });

  group('following a party host to another title', () {
    WatchAnimeController onTitle() => WatchAnimeController()
      ..shortAnimeDetail = _short(title: 'Naruto', url: '/series/naruto/')
      ..mainAnime = _anime(title: 'Naruto');

    Future<void> follow(WatchAnimeController c) => c.openEpisodeByPath(
          '/episode/overflow-1x2/',
          animeTitle: 'Overflow',
          detailUrl: _path,
          posterUrl: '',
        );

    test(
        'an 18+ title with the mode off is refused with its own error, and '
        'the page stays on the title it was on', () async {
      source.answer = (id) => _anime(isAdult: true);
      final c = onTitle();
      await expectLater(
          follow(c),
          throwsA(isA<AdultTitleLocked>()
              .having((e) => e.path, 'path', _path)));
      expect(source.asked, [_path]);
      expect(c.mainAnime.title, 'Naruto');
      expect(c.shortAnimeDetail.detailUrl, '/series/naruto/');
      expect(c.seasonList, isEmpty);
      expect(source.episodesAsked, isEmpty);
      expect(settings.published, isEmpty);
    });

    test('a title on the known list is refused the same', () async {
      titles.mark(_path, adult: true);
      final c = onTitle();
      await expectLater(follow(c), throwsA(isA<AdultTitleLocked>()));
      expect(c.mainAnime.title, 'Naruto');
    });

    test('with the mode on the page moves to the host\'s title', () async {
      mode.setEnabled(true);
      source.answer = (id) => _anime(isAdult: true);
      final c = onTitle();
      // This catalogue has no seasons, so the switch fails further on: what
      // matters is that it was not refused as locked.
      await expectLater(
          follow(c), throwsA(isNot(isA<AdultTitleLocked>())));
      expect(c.mainAnime.title, 'Overflow');
    });

    test('the member is told why, in the sentence for it', () {
      expect(partyFollowFailureMessage(const AdultTitleLocked(_path)),
          'The host moved to an 18+ title. Turn on 18+ mode to follow.');
      expect(partyFollowFailureMessage(StateError('gone')),
          "Couldn't open the host's episode");
    });

    test('turned away, a member leaves the room and a host never does', () {
      expect(turnedAwayLeavesParty(isHost: false), isTrue);
      expect(turnedAwayLeavesParty(isHost: true), isFalse);
    });
  });
}
