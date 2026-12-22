import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_downloads/controllers/manga_downloads_controller.dart';
import 'package:suraj_anime/app/modules/manga_reader/bindings/manga_reader_binding.dart';
import 'package:suraj_anime/app/modules/manga_reader/controllers/manga_reader_controller.dart';
import 'package:suraj_anime/app/modules/manga_reader/views/manga_reader_view.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_runner.dart';
import 'package:suraj_anime/app/utils/volume_keys.dart';

import 'fake_manga_api.dart';

/// Manga chapters follow the anime episode's rewarded-ad rule: every place a
/// chapter opens goes through one gate (openMangaReader), which asks a free
/// reader outside the shared 45-minute window for a short video -- after the
/// chapter's pages are known to exist -- and never interrupts a chapter that
/// is already open.

class _FakeGate {
  bool adsEnabled = true;
  bool adFree = false;
  bool? pages = true;
  bool unlockAnswer = true;
  final calls = <String>[];

  late final MangaChapterGate gate = MangaChapterGate(
    adsEnabled: () => adsEnabled,
    adFreeNow: () => adFree,
    checkPages: (id) async {
      calls.add('pages:$id');
      return pages;
    },
    unlock: (t) async {
      calls.add('unlock:${t.title}|${t.label}|${t.thumbnail}');
      return unlockAnswer;
    },
    unavailable: () => calls.add('unavailable'),
    unlockDownload: (t) async {
      calls.add('download:${t.title}|${t.label}|${t.thumbnail}');
      return unlockAnswer;
    },
    vipOnlyDownloadAll: () async {
      calls.add('vipOnly');
      if (buysVip) adsEnabled = false;
    },
  );

  /// The VIP page sells them a plan.
  bool buysVip = false;

  int get unlocks => calls.where((c) => c.startsWith('unlock')).length;
  int get downloadAsks => calls.where((c) => c.startsWith('download')).length;
}

/// Downloads that only record what was queued.
class _RecordingDownloads extends MangaDownloads {
  _RecordingDownloads()
      : super(
          box: GetStorage(MangaDownloads.boxName),
          root: () async => Directory.systemTemp,
          fetchPages: (_) => Completer<List<String>>().future,
        );
  final queued = <List<String>>[];

  @override
  int enqueue(MangaDetail detail, String slug, List<MangaChapter> chapters) {
    queued.add([for (final c in chapters) c.id]);
    return chapters.length;
  }
}

class _ReaderApi extends FakeMangaApi {
  final pageCalls = <String>[];

  @override
  Future<List<String>> chapterPages(String chapterId) async {
    pageCalls.add(chapterId);
    return ['https://img.example/$chapterId/1.jpg',
      'https://img.example/$chapterId/2.jpg'];
  }

  @override
  Future<MangaProgressResult?> saveProgress(MangaProgressUpdate u) async =>
      const MangaProgressResult();
}

class _NoVolumeKeys implements VolumeKeySource {
  @override
  bool get supported => false;
  @override
  Stream<String> get presses => const Stream.empty();
  @override
  void claim() {}
  @override
  void release() {}
}

final _pixel = MemoryImage(Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]));

Future<void> _frames(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// An app whose reader route is the real reader (faked platform edges).
Future<(_ReaderApi, MangaLocal)> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final api = _ReaderApi()
    ..detailFor = (slug) => MangaDetail.fromJson({
          'title': 'Frieren',
          'thumbnail': 'https://img.example/cover.jpg',
          'chapters': [
            for (var n = 3; n >= 1; n--)
              {'id': 'frieren/chapter-$n', 'number': '$n', 'title': 'Chapter $n'},
          ],
        });
  Get.put<MangaApi>(api);
  final local = MangaLocal(box: GetStorage(MangaLocal.boxName));
  await tester.pumpWidget(GetMaterialApp(
    home: const Scaffold(body: Text('home page')),
    getPages: [
      GetPage(
        name: Routes.READ_MANGA_PAGE,
        page: () => const MangaReaderView(),
        binding: MangaReaderBinding(
          create: (args) => MangaReaderController(
            args: args,
            local: local,
            volumeKeys: _NoVolumeKeys(),
            pageProvider: (_) => _pixel,
            warmDisk: (_) async {},
          ),
        ),
      ),
    ],
  ));
  return (api, local);
}

Future<void> _open(String chapter) async {
  await openMangaReader(
    chapterId: 'frieren/chapter-$chapter',
    title: 'Frieren',
    chapterTitle: 'Chapter $chapter',
    slug: 'frieren',
    thumbnail: 'https://img.example/cover.jpg',
  );
}

/// The real download store with frieren chapters seeded in its index:
/// [states] chapter number -> index state, each with two saved pages on disk
/// except the pages listed in [missing] (chapter number -> page file).
Future<MangaDownloads> _seedDownloads(
  Map<int, String> states, {
  Map<int, String> missing = const {},
}) async {
  // Sync I/O only: real async I/O never completes inside testWidgets.
  final root = Directory.systemTemp.createTempSync('manga_gate_dl');
  final chapters = <String, Map<String, dynamic>>{};
  for (final e in states.entries) {
    final id = 'frieren/chapter-${e.key}';
    final files = ['000.jpg', '001.jpg'];
    final dir = Directory('${root.path}/${mangaDlChapterRelDir('frieren', id)}')
      ..createSync(recursive: true);
    for (final f in files) {
      if (missing[e.key] != f) File('${dir.path}/$f').writeAsBytesSync([1]);
    }
    chapters[id] = {
      'id': id,
      'slug': 'frieren',
      'title': 'Chapter ${e.key}',
      'number': '${e.key}',
      'state': e.value,
      'files': files,
    };
  }
  final box = GetStorage(MangaDownloads.boxName);
  // The in-memory write is immediate; the disk flush is not awaited.
  unawaited(box.write('chapters', chapters));
  unawaited(box.write('titles', {
    'frieren': {'slug': 'frieren', 'title': 'Frieren', 'chapters': []},
  }));
  final dl = Get.put(MangaDownloads(
    box: box,
    root: () async => root,
    // Nothing in these tests may download.
    fetchPages: (_) => Completer<List<String>>().future,
  ));
  await dl.ready;
  return dl;
}

bool _readerOpen(String chapter) =>
    Get.isRegistered<MangaReaderController>(tag: 'frieren/chapter-$chapter');

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('manga_gate').path,
    );
    await GetStorage.init();
    await GetStorage.init(MangaLocal.boxName);
    await GetStorage.init(MangaDownloads.boxName);
  });

  late _FakeGate fake;
  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
    await GetStorage(MangaDownloads.boxName).erase();
    fake = _FakeGate();
    MangaChapterGate.debugOverride = fake.gate;
  });
  tearDown(() {
    MangaChapterGate.debugOverride = null;
    MangaAdultGate.debugInstance = null;
    Get.reset();
  });

  group('openMangaReader (every entry point)', () {
    group('an adult title while 18+ mode is off', () {
      late int asked;
      MangaAdultGate adultGate(bool answer, {bool on = false}) {
        asked = 0;
        final box = <String, Object?>{kAdultModeKey: on};
        final g = MangaAdultGate.memory(ask: () async {
          asked++;
          return answer;
        })
          ..mode = AdultMode(read: (k) => box[k], write: (k, v) => box[k] = v)
          // The phone's lock, confirming whoever asks.
          ..unlock = (() async => DeviceLockResult.success)
          ..mark('frieren', adult: true);
        MangaAdultGate.debugInstance = g;
        return g;
      }

      testWidgets('No to the 18+ question: no reader, no ad', (tester) async {
        await _pumpApp(tester);
        adultGate(false);
        unawaited(_open('2'));
        await _frames(tester);
        expect(asked, 1);
        expect(fake.calls, isEmpty);
        expect(_readerOpen('2'), isFalse);
      });

      testWidgets('Yes turns the mode on and the chapter goes on as usual',
          (tester) async {
        await _pumpApp(tester);
        final g = adultGate(true);
        unawaited(_open('2'));
        await _frames(tester);
        expect(asked, 1);
        expect(g.mode!.isOn, isTrue);
        expect(_readerOpen('2'), isTrue);
      });

      testWidgets('18+ mode on: not asked', (tester) async {
        await _pumpApp(tester);
        adultGate(false, on: true);
        unawaited(_open('2'));
        await _frames(tester);
        expect(asked, 0);
        expect(_readerOpen('2'), isTrue);
      });
    });

    testWidgets('a free reader is asked after the pages check, with manga words',
        (tester) async {
      await _pumpApp(tester);
      unawaited(_open('2'));
      await _frames(tester);

      expect(fake.calls, [
        'pages:frieren/chapter-2',
        'unlock:Frieren|Ch 2|https://img.example/cover.jpg',
      ]);
      expect(_readerOpen('2'), isTrue);
    });

    testWidgets('turned down: no reader, and beforeOpen never runs',
        (tester) async {
      await _pumpApp(tester);
      fake.unlockAnswer = false;
      var recorded = false;
      await openMangaReader(
        chapterId: 'frieren/chapter-2',
        title: 'Frieren',
        chapterTitle: 'Chapter 2',
        beforeOpen: () => recorded = true,
      );
      await _frames(tester);
      expect(_readerOpen('2'), isFalse);
      expect(recorded, isFalse);
      expect(find.text('home page'), findsOneWidget);
    });

    testWidgets('no pages: no ad, no reader, the reason is shown',
        (tester) async {
      await _pumpApp(tester);
      fake.pages = false;
      await _open('2');
      await _frames(tester);
      expect(fake.unlocks, 0);
      expect(fake.calls, ['pages:frieren/chapter-2', 'unavailable']);
      expect(_readerOpen('2'), isFalse);
    });

    testWidgets('the check cancelled: nothing asked, nothing said',
        (tester) async {
      await _pumpApp(tester);
      fake.pages = null;
      await _open('2');
      await _frames(tester);
      expect(fake.calls, ['pages:frieren/chapter-2']);
      expect(_readerOpen('2'), isFalse);
    });

    testWidgets('VIP: straight in, nothing fetched early, nothing asked',
        (tester) async {
      await _pumpApp(tester);
      fake.adsEnabled = false;
      unawaited(_open('2'));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isTrue);
    });

    testWidgets('inside the ad-free window: straight in', (tester) async {
      await _pumpApp(tester);
      fake.adFree = true;
      unawaited(_open('2'));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isTrue);
    });

    testWidgets('continue reading / history (resumeMangaEntry) is gated',
        (tester) async {
      await _pumpApp(tester);
      fake.unlockAnswer = false;
      resumeMangaEntry(const MangaContinueEntry(
        slug: 'frieren',
        title: 'Frieren',
        thumbnail: 'https://img.example/cover.jpg',
        chapterId: 'frieren/chapter-3',
        chapterNumber: '3',
        page: 4,
      ));
      await _frames(tester);
      expect(fake.calls, [
        'pages:frieren/chapter-3',
        'unlock:Frieren|Ch 3|https://img.example/cover.jpg',
      ]);
      expect(_readerOpen('3'), isFalse);
    });

    testWidgets(
        'manga detail: a chapter turned down does not move Continue',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final c = MangaDetailController(
        routeSlug: 'frieren',
        local: local,
        signedIn: () => false,
        setTopic: (_, __) async {},
      );
      c.detail.value = MangaDetail.fromJson({
        'title': 'Frieren',
        'thumbnail': 'https://img.example/cover.jpg',
        'chapters': [
          {'id': 'frieren/chapter-2', 'number': '2', 'title': 'Chapter 2'},
        ],
      });
      final ch = c.detail.value!.chapters.single;

      fake.unlockAnswer = false;
      await c.read(ch);
      await _frames(tester);
      expect(fake.unlocks, 1);
      expect(c.localLastChapter.value, isNull);
      expect(local.lastChapter('frieren'), isNull);
      expect(_readerOpen('2'), isFalse);

      fake.unlockAnswer = true;
      unawaited(c.read(ch));
      await _frames(tester);
      expect(fake.unlocks, 2);
      expect(c.localLastChapter.value, 'frieren/chapter-2');
      expect(_readerOpen('2'), isTrue);
    });

    testWidgets('a second tap while the first is at the gate asks nothing',
        (tester) async {
      await _pumpApp(tester);
      final gateOpen = Completer<bool>();
      MangaChapterGate.debugOverride = MangaChapterGate(
        adsEnabled: () => true,
        adFreeNow: () => false,
        checkPages: (_) async => true,
        unlock: (_) {
          fake.calls.add('unlock');
          return gateOpen.future;
        },
        unavailable: () {},
      );
      unawaited(_open('2'));
      await _frames(tester, 2);
      await _open('2');
      expect(fake.calls, ['unlock']);
      gateOpen.complete(false);
      await _frames(tester);
    });
  });

  group('the reader', () {
    Future<MangaReaderController> openFirst(WidgetTester tester) async {
      fake.adFree = true; // the first chapter was unlocked earlier
      unawaited(_open('1'));
      await _frames(tester);
      fake.adFree = false;
      fake.calls.clear();
      return Get.find<MangaReaderController>(tag: 'frieren/chapter-1');
    }

    testWidgets(
        'the window lapsing mid-chapter interrupts nothing; Next is gated',
        (tester) async {
      await _pumpApp(tester);
      final c = await openFirst(tester);
      expect(c.pageCount, 2);

      // Reading on after the window ended: no dialog.
      c.goToPage(1);
      await _frames(tester);
      expect(fake.calls, isEmpty);

      // Next chapter, turned down: the reader stays on chapter 1.
      fake.unlockAnswer = false;
      await c.openChapter(c.next!);
      await _frames(tester);
      expect(fake.calls, [
        'pages:frieren/chapter-2',
        'unlock:Frieren|Ch 2|https://img.example/cover.jpg',
      ]);
      expect(c.isClosed, isFalse);
      expect(_readerOpen('2'), isFalse);

      // Taken: chapter 2 replaces chapter 1.
      fake.unlockAnswer = true;
      unawaited(c.openChapter(c.next!));
      await _frames(tester);
      expect(_readerOpen('2'), isTrue);
      expect(c.isClosed, isTrue);
    });

    testWidgets('auto-advance never raises the dialog: it waits for a tap',
        (tester) async {
      await _pumpApp(tester);
      final c = await openFirst(tester);
      c.loadingNext = true;
      await c.openChapter(c.next!, automatic: true);
      expect(fake.calls, isEmpty, reason: 'nothing fetched, nothing asked');
      expect(c.isClosed, isFalse);
      expect(_readerOpen('2'), isFalse);
    });

    testWidgets('pages the gate fetched are not fetched again by the reader',
        (tester) async {
      final (api, _) = await _pumpApp(tester);
      fake.adsEnabled = false;
      ChapterPagesHandoff.put('frieren/chapter-2', ['https://img.example/x.jpg']);
      unawaited(_open('2'));
      await _frames(tester);
      final c = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
      expect(c.pages, ['https://img.example/x.jpg']);
      expect(api.pageCalls, isNot(contains('frieren/chapter-2')));
    });
  });

  group('a downloaded chapter opens free (the anime download model)', () {
    testWidgets('openMangaReader(downloaded: true): no gate, no page check',
        (tester) async {
      await _pumpApp(tester);
      unawaited(openMangaReader(
        chapterId: 'frieren/chapter-2',
        title: 'Frieren',
        chapterTitle: 'Chapter 2',
        slug: 'frieren',
        downloaded: true,
      ));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isTrue);
    });

    testWidgets('the downloads list opens a saved chapter with no gate',
        (tester) async {
      await _pumpApp(tester);
      final c = MangaDownloadsController(
          slug: 'frieren', downloads: _RecordingDownloads()..onInit());
      c.open(const MangaDlChapter(
          id: 'frieren/chapter-3',
          slug: 'frieren',
          title: 'Chapter 3',
          state: MangaDlState.done));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('3'), isTrue);
    });

    testWidgets('an online chapter tap is still gated', (tester) async {
      await _pumpApp(tester);
      fake.unlockAnswer = false;
      await _open('2');
      await _frames(tester);
      expect(fake.unlocks, 1);
      expect(_readerOpen('2'), isFalse);
    });
  });

  group('a completely downloaded chapter opens free from any entry point', () {
    Future<MangaReaderController> openFirst(WidgetTester tester) async {
      fake.adFree = true; // the first chapter was unlocked earlier
      unawaited(_open('1'));
      await _frames(tester);
      fake.adFree = false;
      fake.calls.clear();
      return Get.find<MangaReaderController>(tag: 'frieren/chapter-1');
    }

    testWidgets("the reader's Next: no gate, no page check, offline too",
        (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({2: 'done'});
      final c = await openFirst(tester);
      unawaited(c.openChapter(c.next!));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isTrue);
      expect(c.isClosed, isTrue);
    });

    testWidgets("the reader's Previous and auto-advance open it too",
        (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({1: 'done', 3: 'done'});
      fake.adFree = true;
      unawaited(_open('2'));
      await _frames(tester);
      fake.adFree = false;
      fake.calls.clear();
      final c = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
      unawaited(c.openChapter(c.next!, automatic: true));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('3'), isTrue);

      final c3 = Get.find<MangaReaderController>(tag: 'frieren/chapter-3');
      unawaited(c3.openChapter(c3.prev!));
      await _frames(tester);
      expect(_readerOpen('2'), isTrue);
      fake.calls.clear();
      final c2 = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
      unawaited(c2.openChapter(c2.prev!));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('1'), isTrue);
    });

    testWidgets('the detail list and Continue reading open it with no gate',
        (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({2: 'done'});
      unawaited(_open('2'));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isTrue);
    });

    testWidgets('a chapter missing a saved page is still gated',
        (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({2: 'done'}, missing: {2: '001.jpg'});
      final c = await openFirst(tester);
      fake.unlockAnswer = false;
      await c.openChapter(c.next!);
      await _frames(tester);
      expect(fake.calls, [
        'pages:frieren/chapter-2',
        'unlock:Frieren|Ch 2|https://img.example/cover.jpg',
      ]);
      expect(_readerOpen('2'), isFalse);
    });

    testWidgets('a failed (partial) download is still gated', (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({2: 'failed'});
      final c = await openFirst(tester);
      fake.unlockAnswer = false;
      await c.openChapter(c.next!);
      await _frames(tester);
      expect(fake.unlocks, 1);
      expect(_readerOpen('2'), isFalse);
    });

    testWidgets('a chapter not downloaded is still gated, and auto-advance '
        'into it still waits for a tap', (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({3: 'done'});
      final c = await openFirst(tester);
      await c.openChapter(c.next!, automatic: true);
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isFalse);

      fake.unlockAnswer = false;
      await c.openChapter(c.next!);
      await _frames(tester);
      expect(fake.unlocks, 1);
      expect(_readerOpen('2'), isFalse);
    });

    testWidgets('VIP and the ad-free window are unchanged: Next opens free',
        (tester) async {
      await _pumpApp(tester);
      await _seedDownloads({});
      final c = await openFirst(tester);
      fake.adFree = true;
      unawaited(c.openChapter(c.next!));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('2'), isTrue);

      fake.adFree = false;
      fake.adsEnabled = false;
      final c2 = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
      unawaited(c2.openChapter(c2.next!));
      await _frames(tester);
      expect(fake.calls, isEmpty);
      expect(_readerOpen('3'), isTrue);
    });
  });

  group('downloading a chapter goes through the ad gate', () {
    MangaDetailController detailWith(_RecordingDownloads dl, MangaLocal local) {
      final c = MangaDetailController(
        routeSlug: 'frieren',
        local: local,
        signedIn: () => false,
        setTopic: (_, __) async {},
        downloads: dl,
      );
      c.detail.value = MangaDetail.fromJson({
        'title': 'Frieren',
        'thumbnail': 'https://img.example/cover.jpg',
        'chapters': [
          for (var n = 3; n >= 1; n--)
            {'id': 'frieren/chapter-$n', 'number': '$n', 'title': 'Chapter $n'},
        ],
      });
      return c;
    }

    testWidgets('a free reader is asked once, with the chapter in the dialog',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      final n = await c.download([c.detail.value!.chapters[1]]);
      expect(fake.calls,
          ['download:Frieren|Ch 2|https://img.example/cover.jpg']);
      expect(n, 1);
      expect(dl.queued, [
        ['frieren/chapter-2']
      ]);
      expect(fake.unlocks, 0, reason: 'no reader, no chapter unlock');
    });

    testWidgets('an adult title with 18+ off: No queues nothing, no ad',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      var asked = 0;
      final box = <String, Object?>{kAdultModeKey: false};
      MangaAdultGate.debugInstance = MangaAdultGate.memory(ask: () async {
        asked++;
        return false;
      })
        ..mode = AdultMode(read: (k) => box[k], write: (k, v) => box[k] = v)
        ..mark('frieren', adult: true);
      expect(await c.download([c.detail.value!.chapters[1]]), isNull);
      expect(asked, 1);
      expect(fake.calls, isEmpty);
      expect(dl.queued, isEmpty);
    });

    testWidgets('turned down: nothing is queued', (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.unlockAnswer = false;
      expect(await c.download([c.detail.value!.chapters[1]]), isNull);
      expect(fake.downloadAsks, 1);
      expect(dl.queued, isEmpty);
    });

    testWidgets(
        'Download all, free reader: the VIP prompt, no ad, nothing queued',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      expect(c.downloadAllLocked, isTrue);
      expect(await c.downloadAll(), isNull);
      expect(await c.downloadAll(unreadOnly: true), isNull);
      expect(fake.calls, ['vipOnly', 'vipOnly']);
      expect(dl.queued, isEmpty);
    });

    testWidgets('Download all, VIP: the whole batch, no ad, no prompt',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.adsEnabled = false;
      expect(c.downloadAllLocked, isFalse);
      expect(await c.downloadAll(), 3);
      expect(fake.calls, isEmpty);
      expect(dl.queued, [
        ['frieren/chapter-1', 'frieren/chapter-2', 'frieren/chapter-3']
      ]);
    });

    testWidgets('Download all: buying VIP from the prompt starts the batch',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.buysVip = true;
      expect(await c.downloadAll(), 3);
      expect(fake.calls, ['vipOnly']);
      expect(dl.queued, hasLength(1));
    });

    testWidgets('VIP (or ads off on the server): nothing asked',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.adsEnabled = false;
      expect(await c.download([c.detail.value!.chapters[0]]), 1);
      expect(fake.calls, isEmpty);
      expect(dl.queued, hasLength(1));
    });

    testWidgets('inside the 45-minute window a free reader is still asked',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.adFree = true;
      expect(await c.download([c.detail.value!.chapters[0]]), 1);
      expect(fake.downloadAsks, 1);
      expect(dl.queued, hasLength(1));
    });

    testWidgets('inside the window, "Download all" is still VIP-locked',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.adFree = true;
      expect(c.downloadAllLocked, isTrue);
      expect(await c.downloadAll(), isNull);
      expect(fake.calls, ['vipOnly']);
      expect(dl.queued, isEmpty);
    });

    testWidgets('inside the window, a failed ad downloads nothing',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      fake.adFree = true;
      fake.unlockAnswer = false;
      expect(await c.download([c.detail.value!.chapters[0]]), isNull);
      expect(fake.downloadAsks, 1);
      expect(dl.queued, isEmpty);
    });

    testWidgets('a failed chapter tapped again resumes without asking',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      dl.status('frieren/chapter-2').value = MangaDlState.failed('network');
      expect(await c.download([c.detail.value!.chapters[1]]), 1);
      expect(fake.calls, isEmpty);
    });

    testWidgets('a second tap while the gate is up asks nothing more',
        (tester) async {
      final (_, local) = await _pumpApp(tester);
      final dl = _RecordingDownloads()..onInit();
      final c = detailWith(dl, local);
      final answer = Completer<bool>();
      var asks = 0;
      MangaChapterGate.debugOverride = MangaChapterGate(
        adsEnabled: () => true,
        adFreeNow: () => false,
        checkPages: (_) async => true,
        unlock: (_) async => true,
        unavailable: () {},
        unlockDownload: (_) {
          asks++;
          return answer.future;
        },
      );
      final first = c.download([c.detail.value!.chapters[1]]);
      expect(await c.download([c.detail.value!.chapters[1]]), isNull);
      expect(asks, 1);
      answer.complete(true);
      expect(await first, 1);
    });

    test('the live gate: only VIP skips the ad; the window does not',
        () async {
      var ads = true, window = false, asked = 0;
      final gate = MangaChapterGate(
        adsEnabled: () => ads,
        adFreeNow: () => window,
        checkPages: (_) async => true,
        unlock: (_) async => true,
        unavailable: () {},
        unlockDownload: (_) async {
          asked++;
          return false;
        },
      );
      const t = ChapterUnlockTicket(
          chapterId: 'x/1', title: 'X', chapterTitle: 'Chapter 1');
      expect(await gate.allowDownload(t), isFalse);
      expect(asked, 1);
      window = true;
      expect(await gate.allowDownload(t), isFalse,
          reason: 'a failed ad in the window is no free download');
      expect(asked, 2);
      ads = false;
      expect(await gate.allowDownload(t), isTrue);
      expect(asked, 2);
    });
  });

  group('runChapterUnlock (the episode unlock loop, in manga words)', () {
    Future<(bool, List<String>)> run({
      required List<UnlockChoice> choices,
      List<RewardedAdOutcome> ads = const [],
      bool boughtVip = false,
      bool download = false,
    }) async {
      final log = <String>[];
      final choiceQ = [...choices];
      final adQ = [...ads];
      var vip = false;
      final ok = await runChapterUnlock(
        download: download,
        adsEnabled: () => !vip,
        confirm: () async {
          log.add('confirm');
          return choiceQ.removeAt(0);
        },
        adUnavailable: () async {
          log.add('unavailable');
          return choiceQ.removeAt(0);
        },
        showAd: () async {
          log.add('ad');
          return adQ.removeAt(0);
        },
        openVip: () async {
          log.add('vip');
          vip = boughtVip;
        },
        onEarned: () => log.add('window'),
        notice: (title, _) => log.add('notice:$title'),
      );
      return (ok, log);
    }

    test('dismissed: locked, with the chapter notice', () async {
      final (ok, log) = await run(choices: [UnlockChoice.dismissed]);
      expect(ok, isFalse);
      expect(log, ['confirm', 'notice:Chapter locked']);
    });

    test('a watched video grants the shared 45-minute window', () async {
      final (ok, log) = await run(
          choices: [UnlockChoice.watchAd], ads: [RewardedAdOutcome.earned]);
      expect(ok, isTrue);
      expect(log, ['confirm', 'ad', 'window']);
    });

    test('no ad could load: Retry or VIP, never a free chapter', () async {
      var (ok, log) = await run(
        choices: [UnlockChoice.watchAd, UnlockChoice.retry],
        ads: [RewardedAdOutcome.unavailable, RewardedAdOutcome.earned],
      );
      expect(ok, isTrue);
      expect(log, ['confirm', 'ad', 'unavailable', 'ad', 'window']);

      (ok, log) = await run(
        choices: [UnlockChoice.watchAd, UnlockChoice.dismissed],
        ads: [RewardedAdOutcome.unavailable],
      );
      expect(ok, isFalse);
      expect(log, isNot(contains('window')));
    });

    test('closed early or cancelled: no reward, no chapter', () async {
      for (final o in [RewardedAdOutcome.skipped, RewardedAdOutcome.cancelled]) {
        final (ok, log) = await run(choices: [UnlockChoice.watchAd], ads: [o]);
        expect(ok, isFalse);
        expect(log, ['confirm', 'ad', 'notice:No reward earned']);
      }
    });

    test('download: no ad could load offers Retry or VIP, never a free '
        'download', () async {
      var (ok, log) = await run(
        download: true,
        choices: [UnlockChoice.watchAd, UnlockChoice.dismissed],
        ads: [RewardedAdOutcome.unavailable],
      );
      expect(ok, isFalse);
      expect(log, ['confirm', 'ad', 'unavailable']);

      (ok, log) = await run(
        download: true,
        choices: [UnlockChoice.watchAd, UnlockChoice.goVip],
        ads: [RewardedAdOutcome.unavailable],
      );
      expect(ok, isFalse, reason: 'VIP page opened, nothing bought');
      expect(log, ['confirm', 'ad', 'unavailable', 'vip']);

      (ok, log) = await run(
        download: true,
        choices: [UnlockChoice.watchAd],
        ads: [RewardedAdOutcome.earned],
      );
      expect(ok, isTrue);
      expect(log, ['confirm', 'ad', 'window'],
          reason: 'the video buys the shared window too');
    });

    test('download: a dismissal is silent, like the anime download',
        () async {
      final (ok, log) =
          await run(download: true, choices: [UnlockChoice.dismissed]);
      expect(ok, isFalse);
      expect(log, ['confirm']);
    });

    test('VIP: opens only if they bought', () async {
      expect((await run(choices: [UnlockChoice.goVip], boughtVip: true)).$1,
          isTrue);
      expect((await run(choices: [UnlockChoice.goVip])).$1, isFalse);
    });
  });

  test('the live gate reads the same window an anime video buys', () {
    final ads = AdsService();
    final gate = MangaChapterGate.live(ads);
    expect(gate.adFreeNow(), isFalse);
    ads.grantAdFreeWindow();
    expect(gate.adFreeNow(), isTrue);
    expect(gate.adsEnabled(), ads.adsEnabled);
  });
}
