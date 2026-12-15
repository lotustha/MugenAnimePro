import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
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
  );

  int get unlocks => calls.where((c) => c.startsWith('unlock')).length;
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
  });

  late _FakeGate fake;
  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
    fake = _FakeGate();
    MangaChapterGate.debugOverride = fake.gate;
  });
  tearDown(() {
    MangaChapterGate.debugOverride = null;
    Get.reset();
  });

  group('openMangaReader (every entry point)', () {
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

  group('runChapterUnlock (the episode unlock loop, in manga words)', () {
    Future<(bool, List<String>)> run({
      required List<UnlockChoice> choices,
      List<RewardedAdOutcome> ads = const [],
      bool boughtVip = false,
    }) async {
      final log = <String>[];
      final choiceQ = [...choices];
      final adQ = [...ads];
      var vip = false;
      final ok = await runChapterUnlock(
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
