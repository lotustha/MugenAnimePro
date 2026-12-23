import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_home_model.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_continue_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_downloads_card.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/controllers/small_anime_list_grid_controller.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/my_list_downloads_entry.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/small_anime_list_grid_view.dart';
import 'package:suraj_anime/app/modules/cast/cast_ui.dart';
import 'package:suraj_anime/app/modules/downloads/controllers/downloads_controller.dart';
import 'package:suraj_anime/app/modules/downloads/views/downloads_view.dart';
import 'package:suraj_anime/app/modules/home_screen/views/offline_home_view.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/controllers/watch_anime_history_controller.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/download_poster.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// With 18+ mode off, a title known to be 18+ is not listed among the
/// viewer's own things: downloads (page, home shelf, offline home, the My
/// List row's numbers), My List, the watch history, Continue watching and the
/// cast Resume bar.
/// What is stored stays as it is, and everything is back with the mode on.

const _adultPath = '/series/overflow/';

DownloadItem _dl(
  String show,
  int ep, {
  bool isAdult = false,
  DownloadStatus status = DownloadStatus.done,
}) =>
    DownloadItem(
      key: '$show-1x$ep',
      animeTitle: show,
      animeDetailUrl: '/series/$show/',
      posterUrl: '',
      episodeTitle: 'Episode $ep',
      episodeLink: '/episode/$show-1x$ep/',
      season: 1,
      episodeNumber: ep,
      resolution: '720p',
      audioName: 'Hindi',
      audioLang: 'hi',
      totalBytes: 100,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime.utc(2026, 12, 20, 10, ep),
      isAdult: isAdult,
    );

class _Downloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;
  @override
  final RxMap<String, double> progress = <String, double>{}.obs;
  @override
  final RxInt watchProgressRev = 0.obs;
  @override
  int get totalBytesUsed => items.fold(0, (s, i) => s + i.totalBytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends GetxService implements GlobalSettingsProvider {
  @override
  final Rx<Anime?> globalMainAnime = Rx<Anime?>(null);
  @override
  final Rx<Episode?> globalAnimeEpisode = Rx<Episode?>(null);
  @override
  final RxDouble globalProgressBar = 0.0.obs;
  @override
  final Rx<SmallAnimeDetail?> globalShortAnimeDetail =
      Rx<SmallAnimeDetail?>(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;
  int saved = 0;
  @override
  void reArrangeAnimeList() => saved++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _title(String name, [String? path]) => SmallAnimeDetail(
    title: name,
    imageUrl: '',
    detailUrl: path ?? '/series/${name.toLowerCase()}/',
    subCount: 0);

/// Answers every call with nothing; the tests only read CastService.
class _QuietCast implements CastPlatform {
  final _events = StreamController<Map>.broadcast();
  @override
  Stream<Map> get events => _events.stream;
  @override
  Future<bool> init() async => true;
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

Anime _anime({bool isAdult = false, String title = 'Overflow'}) => Anime(
      title: title,
      japaneseTitle: '',
      imageUrl: '',
      watchUrl: '/watch/overflow',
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

void main() {
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_hidden').path,
    );
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    Get.testMode = true;
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
    DownloadPoster.resetForTest();
    DownloadPoster.lookup = (_) async => null;
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    Get.reset();
  });

  group('the downloads that are listed', () {
    late _Downloads downloads;

    setUp(() {
      downloads = Get.put<DownloadService>(_Downloads()) as _Downloads;
      downloads.items.assignAll([
        _dl('naruto', 1),
        _dl('overflow', 1, isAdult: true),
        _dl('overflow', 2, isAdult: true),
        _dl('bleach', 1),
      ]);
    });

    test('leave out the episodes of an 18+ title while the mode is off', () {
      expect(downloads.shownItems.map((i) => i.key),
          ['naruto-1x1', 'bleach-1x1']);
      expect(downloads.hiddenCount, 2);
      expect(downloads.items, hasLength(4), reason: 'nothing is removed');
    });

    test('are all of them with the mode on', () {
      mode.setEnabled(true);
      expect(downloads.shownItems, hasLength(4));
      expect(downloads.hiddenCount, 0);
    });

    test('go by the known list too, for a download saved without the flag',
        () {
      downloads.items.assignAll([_dl('naruto', 1), _dl('overflow', 1)]);
      expect(downloads.hiddenCount, 0);
      titles.mark(_adultPath, adult: true);
      expect(downloads.shownItems.map((i) => i.key), ['naruto-1x1']);
      expect(downloads.hiddenCount, 1);
    });

    test('the Downloads page groups only what is shown', () {
      final controller = DownloadsController();
      expect(controller.groups.map((g) => g.title), isNot(contains('overflow')));
      expect(controller.groups, hasLength(2));

      mode.setEnabled(true);
      expect(controller.groups, hasLength(3));
    });

    test('the offline home is built without them, but its storage is whole',
        () {
      final model = buildOfflineHome(
        items: downloads.shownItems,
        manga: const [],
        storedItems: downloads.items,
        spotOf: (_) => null,
        watchedOf: (_) => false,
      );
      expect(model.series.map((s) => s.title), isNot(contains('overflow')));
      expect(model.animeCountLabel, '2 SERIES · 2 EPS');
      expect(model.animeBytes, 400, reason: 'the storage is what is on disk');
    });

    testWidgets('the My List row counts only what is shown', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MyListDownloadsEntry(downloads: downloads, onTap: () {}),
        ),
      ));
      expect(find.text('2 episodes saved'), findsOneWidget);

      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('4 episodes saved'), findsOneWidget);
    });
  });

  group('the pages that list downloads', () {
    late _Downloads downloads;

    setUp(() {
      downloads = Get.put<DownloadService>(_Downloads()) as _Downloads;
      Get.put(DownloadsController());
    });

    Future<void> pumpPage(WidgetTester tester, Widget page) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(home: page));
      await tester.pump();
    }

    testWidgets('Downloads: the 18+ title is a line, not a row, until unlocked',
        (tester) async {
      downloads.items.assignAll([
        _dl('naruto', 1),
        _dl('overflow', 1, isAdult: true),
        _dl('overflow', 2, isAdult: true),
      ]);
      await pumpPage(tester, const DownloadsView());
      expect(find.text('naruto'), findsOneWidget);
      expect(find.text('overflow'), findsNothing);
      expect(find.text('2 downloads are hidden while 18+ mode is off'),
          findsOneWidget);
      expect(
          tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar)).caption,
          DownloadsController.formatBytes(300),
          reason: 'the storage is what is on disk');

      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('overflow'), findsOneWidget);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsNothing);
    });

    testWidgets('Downloads with only hidden ones: empty, with the line',
        (tester) async {
      downloads.items.assignAll([_dl('overflow', 1, isAdult: true)]);
      await pumpPage(tester, const DownloadsView());
      expect(find.text('Nothing to show here'), findsOneWidget);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsOneWidget);
      expect(find.byType(KiroSearchField), findsNothing);
      expect(find.byType(KiroPill), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a title that becomes known as 18+ leaves the open page',
        (tester) async {
      downloads.items.assignAll([_dl('naruto', 1), _dl('overflow', 1)]);
      await pumpPage(tester, const DownloadsView());
      expect(find.text('overflow'), findsOneWidget);
      titles.mark(_adultPath, adult: true);
      await tester.pump();
      expect(find.text('overflow'), findsNothing);
    });

    testWidgets('the home shelf goes when all of it is hidden',
        (tester) async {
      downloads.items.assignAll([_dl('overflow', 1, isAdult: true)]);
      await pumpPage(tester, const Scaffold(body: DownloadsHomeSection()));
      expect(find.text('Downloads'), findsNothing);
      expect(find.text('overflow'), findsNothing);
    });
  });

  group('My List and the watch history', () {
    late _Storage storage;

    setUp(() {
      storage = Get.put<LocalStorageService>(_Storage()) as _Storage;
      titles.mark(_adultPath, adult: true);
    });

    test('a drag among the shown titles is mapped back to the saved list', () {
      Get.put(SmallAnimeListGridController());
      storage.myAnimeList.assignAll([
        _title('Overflow'),
        _title('Naruto'),
        _title('Bleach'),
        _title('Frieren'),
      ]);
      expect(storage.shownAnimeList.map((t) => t.title),
          ['Naruto', 'Bleach', 'Frieren']);
      // Frieren, third on screen, to the top.
      SmallAnimeListGridView().reorderList(2, 0);
      expect(storage.shownAnimeList.map((t) => t.title),
          ['Frieren', 'Naruto', 'Bleach']);
      expect(storage.myAnimeList.map((t) => t.title),
          containsAll(['Overflow', 'Frieren', 'Naruto', 'Bleach']));
      expect(storage.myAnimeList, hasLength(4));
      expect(storage.saved, 1);
    });

    test('the profile counts are those of the shown lists', () {
      storage.myAnimeList.assignAll([_title('Overflow'), _title('Naruto')]);
      storage.myWatchedHistoryList
          .assignAll([_title('Overflow'), _title('Naruto'), _title('Bleach')]);
      final profile = ProfileController();
      expect(profile.favouriteCount, 1);
      expect(profile.historyCount, 2);
      mode.setEnabled(true);
      expect(profile.favouriteCount, 2);
      expect(profile.historyCount, 3);
    });

    testWidgets('the history page is empty when all of it is hidden',
        (tester) async {
      storage.myWatchedHistoryList.assignAll([_title('Overflow')]);
      Get.put(WatchAnimeHistoryController());
      await tester
          .pumpWidget(const GetMaterialApp(home: WatchAnimeHistoryView()));
      await tester.pump();
      expect(find.text('No history yet'), findsNothing);
      expect(find.text(kAdultHiddenTitlesLine), findsOneWidget);
      expect(storage.myWatchedHistoryList, hasLength(1));

      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('Overflow'), findsOneWidget);
    });
  });

  group('the line that says downloads are hidden', () {
    Future<void> pumpNote(WidgetTester tester, int count,
        {Future<void> Function()? onUnlock}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AdultHiddenNote(count: count, onUnlock: onUnlock),
        ),
      ));
    }

    test('counts one and many', () {
      expect(adultHiddenDownloadsLine(1),
          '1 download is hidden while 18+ mode is off');
      expect(adultHiddenDownloadsLine(3),
          '3 downloads are hidden while 18+ mode is off');
    });

    testWidgets('draws nothing when nothing is hidden', (tester) async {
      await pumpNote(tester, 0);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsNothing);
      expect(find.textContaining('hidden'), findsNothing);
    });

    testWidgets('says how many and offers Unlock, once per attempt',
        (tester) async {
      var asked = 0;
      final gate = Completer<void>();
      await pumpNote(tester, 2, onUnlock: () {
        asked++;
        return gate.future;
      });
      expect(find.text('2 downloads are hidden while 18+ mode is off'),
          findsOneWidget);

      await tester.tap(find.byKey(AdultHiddenNote.unlockKey));
      await tester.pump();
      await tester.tap(find.byKey(AdultHiddenNote.unlockKey));
      await tester.pump();
      expect(asked, 1, reason: 'the phone is still asking');

      gate.complete();
      await tester.pump();
      await tester.tap(find.byKey(AdultHiddenNote.unlockKey));
      await tester.pump();
      expect(asked, 2);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
              size: Size(320, 640), textScaler: TextScaler.linear(1.6)),
          child: const Scaffold(body: AdultHiddenNote(count: 12)),
        ),
      ));
      expect(tester.takeException(), isNull);
    });

    OfflineHomeModel offline(List<DownloadItem> shown) => buildOfflineHome(
          items: shown,
          manga: const [],
          spotOf: (_) => null,
          watchedOf: (_) => false,
        );

    Future<void> pumpOffline(WidgetTester tester, List<DownloadItem> shown,
        int hidden) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OfflineDownloadsBody(
            model: offline(shown),
            hiddenCount: hidden,
            filter: OfflineFilter.all,
            banner: const SizedBox(height: 64),
            onFilter: (_) {},
            onPlay: (_) {},
            onUnfinished: (_) {},
            onRemove: (_) {},
            onOpenManga: (_) {},
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('offline home with only hidden downloads: empty, with the line',
        (tester) async {
      await pumpOffline(tester, const [], 2);
      expect(find.text('Nothing to show here'), findsOneWidget);
      expect(find.text('2 downloads are hidden while 18+ mode is off'),
          findsOneWidget);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('offline home with some hidden: the rows, then the line',
        (tester) async {
      await pumpOffline(tester, [_dl('naruto', 1)], 1);
      expect(find.text('Downloaded anime'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.byKey(AdultHiddenNote.unlockKey), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('1 download is hidden while 18+ mode is off'),
          findsOneWidget);
    });

    testWidgets('offline home with nothing hidden has no line',
        (tester) async {
      await pumpOffline(tester, [_dl('naruto', 1)], 0);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsNothing);
      await pumpOffline(tester, const [], 0);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsNothing);
    });

    testWidgets('the Storage tab explains the bytes of what is not counted',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OfflineStorageTab(
            model: offline([_dl('naruto', 1)]),
            hiddenCount: 3,
            manual: false,
            onManual: (_) {},
            onManage: () {},
          ),
        ),
      ));
      expect(find.text('3 downloads are hidden while 18+ mode is off'),
          findsOneWidget);
    });
  });

  group('Continue watching', () {
    List<String> names(List<ResumeEntry> entries) =>
        [for (final e in entries) e.item.title];

    test('a title stored as 18+ is not offered while the mode is off', () {
      List<ResumeEntry> entries() => resumeEntries(
            short: _title('Overflow'),
            main: _anime(isAdult: true),
            history: [_title('Naruto')],
          );
      expect(names(entries()), ['Naruto']);
      expect(entries().single.inProgress, isFalse);
      mode.setEnabled(true);
      expect(names(entries()), ['Overflow', 'Naruto']);
    });

    test('nor one whose path is on the known list', () {
      List<ResumeEntry> entries() => resumeEntries(
          short: _title('Overflow'), main: _anime(), history: const []);
      expect(names(entries()), ['Overflow']);
      titles.mark(_adultPath, adult: true);
      expect(entries(), isEmpty);
    });

    test('with no listing entry it goes by the stored flag alone', () {
      expect(
          resumeEntries(
              short: null, main: _anime(isAdult: true), history: const []),
          isEmpty);
    });

    test('a history title is left out by its path', () {
      titles.mark(_adultPath, adult: true);
      expect(
          names(resumeEntries(
              short: null,
              main: null,
              history: [_title('Overflow'), _title('Naruto')])),
          ['Naruto']);
    });

    test('a hidden title in progress does not come back as a history card', () {
      // The history holds it under a path nobody has called 18+.
      expect(
          names(resumeEntries(
              short: _title('Overflow'),
              main: _anime(isAdult: true),
              history: [_title('Overflow', '/anikoto/overflow'),
                _title('Naruto')])),
          ['Naruto']);
    });

    test('hidden titles do not use up the places on the strip', () {
      final adult = [for (var i = 0; i < 10; i++) _title('X$i')];
      for (final t in adult) {
        titles.mark(t.detailUrl, adult: true);
      }
      final entries = resumeEntries(short: null, main: null, history: [
        ...adult,
        for (var i = 0; i < 20; i++) _title('H$i'),
      ]);
      expect(names(entries), [for (var i = 0; i < kContinueMax; i++) 'H$i']);
    });

    for (final (name, row) in const [
      ('the strip', KiroContinueWatching() as Widget),
      ('the older row', HomeContinueRow() as Widget),
    ]) {
      testWidgets('$name draws the shown titles only, and follows the mode',
          (tester) async {
        final settings =
            Get.put<GlobalSettingsProvider>(_Settings()) as _Settings;
        final storage = Get.put<LocalStorageService>(_Storage()) as _Storage;
        settings.globalMainAnime.value = _anime(isAdult: true);
        settings.globalShortAnimeDetail.value = _title('Overflow');
        await tester.pumpWidget(GetMaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: row))));
        expect(find.text('Continue watching'), findsNothing);

        storage.myWatchedHistoryList.add(_title('Naruto'));
        await tester.pump();
        expect(find.text('Naruto'), findsOneWidget);
        expect(find.text('Overflow'), findsNothing);

        mode.setEnabled(true);
        await tester.pump();
        expect(find.text('Overflow'), findsOneWidget);
        expect(find.text('Naruto'), findsOneWidget);
      });
    }
  });

  group('the last cast', () {
    LastCast last({String titlePath = '', bool isAdult = false}) => LastCast(
          episodeKey: 'https://x.io/episode/overflow-1x5',
          series: 'Overflow',
          episodeLabel: 'E5',
          poster: '',
          position: const Duration(minutes: 7),
          duration: const Duration(minutes: 23),
          savedAt: DateTime.now(),
          titlePath: titlePath,
          isAdult: isAdult,
        );

    test('keeps its title and the 18+ flag through storage and updates', () {
      final stored = LastCast.tryFrom(
          last(titlePath: _adultPath, isAdult: true).toJson());
      expect(stored!.titlePath, _adultPath);
      expect(stored.isAdult, isTrue);

      final moved = stored.at(const Duration(minutes: 9),
          const Duration(minutes: 23), DateTime.now());
      expect(moved.titlePath, _adultPath);
      expect(moved.isAdult, isTrue);
    });

    test('a record from before they were kept reads as an ordinary title', () {
      final json = last(titlePath: _adultPath, isAdult: true).toJson()
        ..remove('title')
        ..remove('adult');
      final old = LastCast.tryFrom(json)!;
      expect(old.titlePath, '');
      expect(old.isAdult, isFalse);
    });

    group('on Home', () {
      late CastService cast;

      setUp(() {
        cast = Get.put(CastService(platform: _QuietCast()), permanent: true);
        cast.deviceName.value = 'TV';
        cast.session.value = CastSessionState.none;
        cast.resumeOffer.value = true;
      });

      test('is not offered back for an 18+ title while the mode is off', () {
        cast.lastCast.value = last(titlePath: _adultPath, isAdult: true);
        expect(cast.canResume, isFalse);
        mode.setEnabled(true);
        expect(cast.canResume, isTrue);
      });

      test('nor for a title that is on the known list', () {
        cast.lastCast.value = last(titlePath: _adultPath);
        expect(cast.canResume, isTrue);
        titles.mark(_adultPath, adult: true);
        expect(cast.canResume, isFalse);
      });

      test('an ordinary title is offered as before', () {
        cast.lastCast.value = last(titlePath: '/series/naruto/');
        expect(cast.canResume, isTrue);
      });

      testWidgets('the bar goes when the mode is turned off', (tester) async {
        mode.setEnabled(true);
        cast.lastCast.value = last(titlePath: _adultPath, isAdult: true);
        await tester.pumpWidget(const GetMaterialApp(
            home: Scaffold(
                body: Align(
                    alignment: Alignment.bottomCenter,
                    child: MiniCastBar()))));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(const ValueKey('castResume')), findsOneWidget);

        mode.setEnabled(false);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(const ValueKey('castResume')), findsNothing);
      });
    });
  });
}
