import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/my_list_downloads_entry.dart';
import 'package:suraj_anime/app/modules/downloads/controllers/downloads_controller.dart';
import 'package:suraj_anime/app/modules/downloads/views/downloads_view.dart';
import 'package:suraj_anime/app/modules/home_screen/views/offline_home_view.dart';
import 'package:suraj_anime/app/modules/manga_history/controllers/manga_history_controller.dart';
import 'package:suraj_anime/app/modules/manga_history/views/manga_history_view.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_sections.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/download_poster.dart';

import 'fake_manga_api.dart';

/// With 18+ mode off, a manga marked 18+ is not listed among the viewer's own
/// things: the downloads, Continue reading, "Because you read" and the
/// reading history. What is stored stays as it is.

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

/// The reading history in pages of its own.
class _PagedHistory extends FakeMangaApi {
  _PagedHistory(this.pages);
  final List<List<String>> pages;
  final asked = <int>[];

  /// Pages that fail while they are in here.
  final failing = <int>{};

  @override
  Future<MangaPage<MangaContinueEntry>?> history({int page = 1}) async {
    asked.add(page);
    if (failing.contains(page)) throw const MangaApiException(502, 'down');
    return MangaPage(
      [for (final s in pages[page - 1]) entry(s, title: 'Title $s')],
      hasNextPage: page < pages.length,
    );
  }
}

void main() {
  late AdultMode mode;
  late MangaAdultGate gate;
  late GetStorage homeBox;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_manga_hidden').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await GetStorage.init(MangaLocal.boxName);
    await GetStorage.init(MangaDownloads.boxName);
    homeBox = GetStorage(MangaLocal.boxName);
  });

  setUp(() {
    Get.reset();
    final flags = <String, Object?>{};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    gate = MangaAdultGate.memory(ask: () async => false);
    MangaAdultGate.debugInstance = gate;
    DownloadPoster.resetForTest();
    DownloadPoster.lookup = (_) async => null;
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    MangaAdultGate.debugInstance = null;
    Get.reset();
  });

  /// The manga downloader over an index of [chapters]: slug to the states of
  /// its chapters.
  Future<MangaDownloads> manga(Map<String, List<String>> chapters) async {
    final box = GetStorage(MangaDownloads.boxName);
    await box.erase();
    await box.write('titles', {
      for (final slug in chapters.keys)
        slug: {'slug': slug, 'title': 'Title $slug', 'thumbnail': ''},
    });
    await box.write('chapters', {
      for (final e in chapters.entries)
        for (var i = 0; i < e.value.length; i++)
          '${e.key}/chapter-${i + 1}': {
            'id': '${e.key}/chapter-${i + 1}',
            'slug': e.key,
            'title': 'Chapter ${i + 1}',
            'number': i + 1.0,
            'state': e.value[i],
            'error': null,
          },
    });
    final root = Directory.systemTemp.createTempSync('hidden_manga');
    return Get.put<MangaDownloads>(MangaDownloads(
      box: box,
      root: () async => root,
      dio: Dio(),
      fetchPages: (_) => Completer<List<String>>().future,
    ));
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(home: page));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('the gate', () {
    test('its revision goes up only when a mark changes the set', () {
      expect(gate.revision.value, 0);
      gate.mark('smut', adult: false);
      expect(gate.revision.value, 0, reason: 'it was not marked');
      gate.mark('smut', adult: true);
      expect(gate.revision.value, 1);
      gate.mark('smut', adult: true);
      gate.mark('', adult: true);
      expect(gate.revision.value, 1);
      gate.mark('smut', adult: false);
      expect(gate.revision.value, 2);
    });

    testWidgets('an Obx that follows the lock is built again on every change',
        (tester) async {
      var builds = 0;
      await tester.pumpWidget(Obx(() {
        builds++;
        followMangaAdultLock();
        return const SizedBox.shrink();
      }));
      expect(builds, 1);
      gate.mark('smut', adult: true);
      await tester.pump();
      expect(builds, 2);
      mode.setEnabled(true);
      await tester.pump();
      expect(builds, 3);
    });

    test('mangaShown leaves the closed ones out, and none with the mode on',
        () {
      gate.mark('smut', adult: true);
      const all = ['frieren', 'smut', 'naruto'];
      expect(mangaShown(all, (s) => s), ['frieren', 'naruto']);
      mode.setEnabled(true);
      expect(mangaShown(all, (s) => s), all);
    });

    test('with no gate loaded nothing is hidden, and none is built', () {
      MangaAdultGate.debugInstance = null;
      followMangaAdultLock();
      expect(mangaShown(['a'], (s) => s), ['a']);
      expect(mangaTitleLocked('a'), isFalse);
      expect(MangaAdultGate.loaded, isNull);
    });
  });

  group('downloaded manga', () {
    const index = {
      'frieren': ['done', 'done'],
      'smut': ['done', 'done', 'failed'],
    };

    test('titles and counts leave a closed title out, the index keeps it',
        () async {
      final dl = await manga(index);
      expect(dl.shownTitles(), hasLength(2));
      expect(dl.hiddenChapterCount, 0);

      gate.mark('smut', adult: true);
      expect(dl.shownTitles().map((t) => t.slug), ['frieren']);
      expect(dl.shownChapterCounts, (saved: 2, active: 0, failed: 0));
      expect(dl.hiddenChapterCount, 3);
      expect(hiddenMangaChapters(), 3);
      expect(dl.titles(), hasLength(2));
      expect(dl.chapterCounts, (saved: 4, active: 0, failed: 1));

      mode.setEnabled(true);
      expect(dl.shownTitles(), hasLength(2));
      expect(dl.hiddenChapterCount, 0);
    });

    testWidgets('the Downloads page: the section goes, the line counts it',
        (tester) async {
      Get.put<DownloadService>(_Downloads());
      Get.put(DownloadsController());
      await tester.runAsync(() => manga(index));
      await show(tester, const DownloadsView());
      expect(find.text('Title smut'), findsOneWidget);

      gate.mark('smut', adult: true);
      await tester.pump();
      expect(find.text('Title frieren'), findsOneWidget);
      expect(find.text('Title smut'), findsNothing);
      expect(find.text('3 downloads are hidden while 18+ mode is off'),
          findsOneWidget);

      gate.mark('frieren', adult: true);
      await tester.pump();
      expect(find.text('Nothing to show here'), findsOneWidget);
      expect(find.text('5 downloads are hidden while 18+ mode is off'),
          findsOneWidget);
    });

    testWidgets('the My List row counts only the shown chapters',
        (tester) async {
      final dl = await tester.runAsync(() => manga(index));
      gate.mark('smut', adult: true);
      await show(
          tester,
          Scaffold(
              body: MyListDownloadsEntry(
                  downloads: _Downloads(), manga: dl, onTap: () {})));
      expect(find.text('2 chapters saved'), findsOneWidget);
      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('4 chapters saved'), findsOneWidget);
    });

    testWidgets('the offline home: neither tile nor search, but the line',
        (tester) async {
      Get.put<DownloadService>(_Downloads());
      await tester.runAsync(() => manga(index));
      gate.mark('smut', adult: true);
      final offline = OfflineModeService();
      addTearDown(offline.onClose);
      await show(tester, OfflineHome(mode: offline));
      expect(find.byKey(const ValueKey('offline-manga-frieren')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('offline-manga-smut')), findsNothing);
      expect(find.text('1 SERIES'), findsOneWidget);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsOneWidget);

      offline.offlineTab.value = OfflineModeService.tabStorage;
      await tester.pump();
      expect(find.text('2 chapters · 1 series'), findsOneWidget);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsOneWidget);

      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('4 chapters · 2 series'), findsOneWidget);
      expect(find.byKey(AdultHiddenNote.unlockKey), findsNothing);
    });
  });

  group('the Manga tab', () {
    MangaHomeController home(FakeMangaApi api) {
      Get.put<MangaApi>(api);
      return MangaHomeController(box: homeBox);
    }

    testWidgets('Continue reading leaves a closed title out, heading and all',
        (tester) async {
      Get.put<MangaHomeController>(_Quiet(homeBox)).continueEntries.value = [
        entry('smut'),
        entry('frieren'),
      ];
      await show(tester, const Scaffold(body: MangaContinueSection()));
      expect(find.text('smut'), findsOneWidget);

      gate.mark('smut', adult: true);
      await tester.pump();
      expect(find.text('smut'), findsNothing);
      expect(find.text('frieren'), findsOneWidget);

      gate.mark('frieren', adult: true);
      await tester.pump();
      expect(find.text('Continue reading'), findsNothing);
      expect(find.byKey(const ValueKey('manga-continue-row')), findsNothing);

      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('smut'), findsOneWidget);
    });

    FakeMangaApi recApi() => FakeMangaApi()
      ..continueEntries = [
        entry('smut', title: 'Smut'),
        entry('frieren', title: 'Frieren'),
      ]
      ..detailFor =
          ((s) => detailWith(s == 'smut' ? ['Drama'] : ['Fantasy']))
      ..searchByGenres = {
        'Drama': [card('d1'), card('d2'), card('d3')],
        'Fantasy': [card('f1'), card('f2'), card('f3')],
      };

    test('"Because you read" names the newest title that is not closed',
        () async {
      gate.mark('smut', adult: true);
      final c = home(recApi());
      await c.refreshAll();
      await c.recommendationsLoaded;
      expect(c.recSeed.value!.title, 'Frieren');
      expect(c.becauseRow.map((m) => m.slug), ['f1', 'f2', 'f3']);
      expect(c.recExclude.value!.slugs, containsAll(['smut', 'frieren']),
          reason: 'what was read is still not recommended');
    });

    test('a title only its details call 18+ is marked, not named', () async {
      final api = recApi();
      final plain = api.detailFor!;
      api.detailFor = (s) =>
          s == 'smut' ? detailWith(['Drama'], isAdult: true) : plain(s);
      final c = home(api);
      await c.refreshAll();
      await c.recommendationsLoaded;
      expect(gate.isAdult('smut'), isTrue);
      expect(c.recSeed.value!.title, 'Frieren');
    });

    test('with every one in progress closed, the history names it', () async {
      gate.mark('smut', adult: true);
      final c = home(recApi()
        ..continueEntries = [entry('smut', title: 'Smut')]
        ..historyEntries = [
          entry('smut', title: 'Smut'),
          entry('frieren', title: 'Frieren'),
        ]);
      await c.refreshAll();
      await c.recommendationsLoaded;
      expect(c.recSeed.value!.title, 'Frieren');
    });

    test('a seed that becomes closed takes its row with it', () async {
      final c = home(recApi());
      await c.refreshAll();
      await c.recommendationsLoaded;
      expect(c.recSeed.value!.title, 'Smut');
      expect(c.becauseRow, isNotEmpty);
      gate.mark('smut', adult: true);
      expect(c.becauseRow, isEmpty);
      mode.setEnabled(true);
      expect(c.becauseRow, isNotEmpty);
    });
  });

  group('the reading history', () {
    Future<_PagedHistory> open(WidgetTester tester, List<List<String>> pages,
        {Set<int> failing = const {}}) async {
      final api = _PagedHistory(pages)..failing.addAll(failing);
      Get.put<MangaApi>(api);
      Get.put(MangaHistoryController(
          api: api, local: MangaLocal(box: homeBox), signedIn: () => true));
      await show(tester, const MangaHistoryView());
      return api;
    }

    List<String> many(String name, int n) =>
        [for (var i = 0; i < n; i++) '$name$i'];

    void close(Iterable<String> slugs) {
      for (final s in slugs) {
        gate.mark(s, adult: true);
      }
    }

    testWidgets('leaves a closed title out and brings it back with the mode',
        (tester) async {
      close(['smut']);
      await open(tester, [
        ['smut', 'frieren']
      ]);
      expect(find.text('Title frieren'), findsOneWidget);
      expect(find.text('Title smut'), findsNothing);
      mode.setEnabled(true);
      await tester.pump();
      expect(find.text('Title smut'), findsOneWidget);
    });

    testWidgets('pages that are all hidden are passed over by themselves',
        (tester) async {
      close([...many('x', 20), ...many('y', 20)]);
      final api = await open(tester, [
        many('x', 20),
        many('y', 20),
        ['frieren'],
      ]);
      expect(api.asked, [1, 2, 3]);
      expect(find.text('Title frieren'), findsOneWidget);
      expect(find.text('Nothing read yet'), findsNothing);
    });

    testWidgets('all of it hidden, to the last page: the empty state',
        (tester) async {
      close([...many('x', 20), 'y']);
      final api = await open(tester, [
        many('x', 20),
        ['y'],
      ]);
      expect(api.asked, [1, 2]);
      expect(find.text('Nothing read yet'), findsOneWidget);
      expect(find.byType(MangaGridSkeleton), findsNothing);
    });

    testWidgets('a failed page stops the search and offers Retry',
        (tester) async {
      close(many('x', 20));
      final api = await open(
          tester,
          [
            many('x', 20),
            ['frieren'],
          ],
          failing: {2});
      expect(api.asked, [1, 2], reason: 'a failure is not asked again');
      expect(find.text('Couldn’t load your history.'), findsOneWidget);
      api.failing.clear();
      await tester.tap(find.text('Retry'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Title frieren'), findsOneWidget);
    });

    testWidgets('with nothing hidden the next page still waits for a scroll',
        (tester) async {
      final api = await open(tester, [
        ['a'],
        ['b'],
      ]);
      expect(api.asked, [1]);
      expect(find.text('Title b'), findsNothing);
    });
  });
}

/// The Manga tab's controller without the load its onInit starts.
class _Quiet extends MangaHomeController {
  _Quiet(GetStorage box) : super(box: box);
  @override
  // ignore: must_call_super
  void onInit() {}
}
