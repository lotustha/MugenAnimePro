import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/manga/reader_mode.dart' show ReaderScreen;
import 'package:suraj_anime/app/modules/manga_reader/bindings/manga_reader_binding.dart';
import 'package:suraj_anime/app/modules/manga_reader/controllers/manga_reader_controller.dart';
import 'package:suraj_anime/app/modules/manga_reader/views/manga_reader_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/volume_keys.dart';

import 'fake_manga_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _chapterId = 'frieren/chapter-1';

/// [FakeMangaApi] plus the two reader calls.
class _ReaderApi extends FakeMangaApi {
  List<String> pages = const [
    'https://img-r1.2xstorage.com/frieren/1/1.jpg',
    'https://img-r1.2xstorage.com/frieren/1/2.jpg',
    'https://img-r1.2xstorage.com/frieren/1/3.jpg',
  ];
  final pageCalls = <String>[];
  final progress = <MangaProgressUpdate>[];

  @override
  Future<List<String>> chapterPages(String chapterId) async {
    pageCalls.add(chapterId);
    return pages;
  }

  @override
  Future<MangaProgressResult?> saveProgress(MangaProgressUpdate u) async {
    progress.add(u);
    return const MangaProgressResult();
  }
}

class _FakeVolumeKeys implements VolumeKeySource {
  final events = StreamController<String>.broadcast();
  int claims = 0;

  @override
  bool get supported => true;

  @override
  Stream<String> get presses => events.stream;

  @override
  void claim() => claims++;

  @override
  void release() => claims--;
}

/// A 1×1 transparent PNG: pages never touch the network or the disk cache.
final _pixel = MemoryImage(Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]));

class _Harness {
  final _ReaderApi api;
  final _FakeVolumeKeys keys;
  _Harness(this.api, this.keys);

  MangaReaderController get c =>
      Get.find<MangaReaderController>(tag: _chapterId);
}

Future<_Harness> _pump(
  WidgetTester tester, {
  String? mode,
  bool volumeKeys = false,
  bool keepSaved = false,
  Size size = const Size(1080, 2400),
  double pixelRatio = 2.75,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);

  final box = GetStorage(MangaLocal.boxName);
  if (mode != null) await box.write('manga_reader_mode_frieren', mode);
  if (!keepSaved) await box.write('manga_reader_volume_keys', volumeKeys);

  final api = _ReaderApi()
    ..detailFor = (slug) => MangaDetail.fromJson({
          'title': 'Frieren',
          'chapters': [
            for (var n = 3; n >= 1; n--)
              {'id': 'frieren/chapter-$n', 'number': '$n'},
          ],
        });
  Get.put<MangaApi>(api);
  final keys = _FakeVolumeKeys();
  const ctx = MangaReaderContext(
    chapterId: _chapterId,
    displayTitle: 'Frieren',
    chapterTitle: 'Chapter 1',
    slug: 'frieren',
  );
  final local = MangaLocal(box: box);
  await tester.pumpWidget(GetMaterialApp(
    home: const Scaffold(body: Text('detail page')),
    getPages: [
      GetPage(
        name: Routes.READ_MANGA_PAGE,
        page: () => const MangaReaderView(),
        // The real binding, with the platform edges faked.
        binding: MangaReaderBinding(
          create: (args) => MangaReaderController(
            args: args,
            local: local,
            volumeKeys: keys,
            pageProvider: (_) => _pixel,
            warmDisk: (_) async {},
          ),
        ),
      ),
    ],
  ));
  Get.toNamed(Routes.READ_MANGA_PAGE, arguments: ctx.toJson());
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return _Harness(api, keys);
}

/// Lets a page-turn animation run to the end. (No pumpAndSettle: page
/// placeholders spin forever.)
Future<void> _turnSettles(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpFor(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pops the reader and lets its final save and route animation finish.
Future<void> _leave(WidgetTester tester) async {
  Get.back();
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('manga_gs').path,
    );
    await GetStorage.init(MangaLocal.boxName);
  });

  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
  });
  tearDown(Get.reset);

  testWidgets('with no saved choice the reader opens in horizontal paging',
      (tester) async {
    final h = await _pump(tester);
    expect(h.c.mode, ReaderMode.pagedLtr);
  });

  testWidgets('the vertical reader builds every page and then the end card',
      (tester) async {
    final h = await _pump(tester, mode: 'vertical');
    expect(h.api.pageCalls, [_chapterId]);
    expect(h.c.mode, ReaderMode.vertical);
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('reader-page-$i'), skipOffstage: false),
          findsOneWidget);
    }
    expect(find.byKey(const ValueKey('reader-page-3'), skipOffstage: false),
        findsNothing);
    expect(find.byKey(const ValueKey('reader-end-card'), skipOffstage: false),
        findsOneWidget);
    // Chapter 2 follows chapter 1.
    expect(find.text('Next chapter — Chapter 2', skipOffstage: false),
        findsOneWidget);
    await _leave(tester);
  });

  group('the vertical strip', () {
    /// How wide page [i] is drawn.
    double pageWidth(WidgetTester tester, [int i = 0]) => tester
        .getSize(find
            .descendant(
                of: find.byKey(ValueKey('reader-page-$i'), skipOffstage: false),
                matching: find.byType(RepaintBoundary, skipOffstage: false))
            .first)
        .width;

    for (final size in const [Size(1164, 776), Size(776, 1242)]) {
      testWidgets('a tablet $size: a page is 720 wide, centred',
          (tester) async {
        await _pump(tester, mode: 'vertical', size: size, pixelRatio: 1);
        expect(pageWidth(tester), 720);
        final page = tester.getRect(find
            .descendant(
                of: find.byKey(const ValueKey('reader-page-0'),
                    skipOffstage: false),
                matching: find.byType(RepaintBoundary, skipOffstage: false))
            .first);
        expect(page.center.dx, size.width / 2);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('a tablet window narrower than 720: the page fills it',
        (tester) async {
      await _pump(tester,
          mode: 'vertical', size: const Size(620, 900), pixelRatio: 1);
      expect(pageWidth(tester), 620);
      await _leave(tester);
    });

    testWidgets('a phone: the page fills the width, as before', (tester) async {
      await _pump(tester,
          mode: 'vertical', size: const Size(390, 844), pixelRatio: 1);
      expect(pageWidth(tester), 390);
      await _leave(tester);
    });

    // A phone is held upright in the reader; if a window that wide ever
    // reaches it, it keeps the cap it had.
    testWidgets('a phone turned sideways keeps its 820 cap', (tester) async {
      await _pump(tester,
          mode: 'vertical', size: const Size(900, 400), pixelRatio: 1);
      expect(pageWidth(tester), 820);
      await _leave(tester);
    });
  });

  testWidgets('volume down turns to the next page in paged mode',
      (tester) async {
    final h = await _pump(tester, mode: 'pagedLtr', volumeKeys: true);
    expect(h.c.mode, ReaderMode.pagedLtr);
    expect(h.keys.claims, 1);
    expect(h.c.page, 0);

    h.keys.events.add('down');
    await _turnSettles(tester);
    expect(h.c.page, 1);

    await _leave(tester);
    // Leaving hands the keys back to the system volume.
    expect(h.keys.claims, 0);
  });

  testWidgets('leaving the reader saves the last visible page once',
      (tester) async {
    final h = await _pump(tester, mode: 'pagedLtr', volumeKeys: true);
    h.keys.events.add('down');
    await _turnSettles(tester);
    expect(h.api.progress, isEmpty);

    await _leave(tester);
    expect(h.api.progress, hasLength(1));
    final u = h.api.progress.single;
    expect(u.chapterId, _chapterId);
    expect(u.slug, 'frieren');
    expect(u.page, 1); // 0-based: the second page
    expect(u.totalPages, 3);
    expect(u.completed, isFalse);

    // No late duplicate from the save timer.
    await tester.pump(const Duration(seconds: 5));
    expect(h.api.progress, hasLength(1));
  });

  testWidgets('Next chapter replaces the reader with the next chapter',
      (tester) async {
    final h = await _pump(tester);
    final first = h.c;
    first.openChapter(first.next!);
    await _pumpFor(tester, 10);

    expect(h.api.pageCalls, [_chapterId, 'frieren/chapter-2']);
    final second = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
    expect(second.chapterTitle, 'Chapter 2');
    expect(second.prev?.id, _chapterId);
    expect(first.isClosed, isTrue);
    expect(find.text('Chapter 2'), findsOneWidget);

    // Replaced, not stacked: back leaves the reader entirely.
    Get.back();
    await _pumpFor(tester, 10);
    expect(find.text('detail page'), findsOneWidget);
    expect(second.isClosed, isTrue);
  });

  testWidgets('reopening a chapter starts at the page of the new open',
      (tester) async {
    final h = await _pump(tester, mode: 'pagedLtr');
    Get.back();
    await _pumpFor(tester, 10);

    Future<MangaReaderController> open(int pageIndex) async {
      Get.toNamed(Routes.READ_MANGA_PAGE,
          arguments: const MangaReaderContext(
            chapterId: _chapterId,
            displayTitle: 'Frieren',
            chapterTitle: 'Chapter 1',
            slug: 'frieren',
          ).toJson()
            ..['pageIndex'] = pageIndex);
      await _pumpFor(tester, 10);
      return h.c;
    }

    final first = await open(1);
    expect(first.args.pageIndex, 1);
    expect(first.page, 1);
    Get.back();
    await _pumpFor(tester, 10);
    expect(first.isClosed, isTrue);

    final second = await open(2);
    expect(identical(second, first), isFalse);
    expect(second.args.pageIndex, 2);
    expect(second.page, 2);
    Get.back();
    await _pumpFor(tester, 10);
  });

  testWidgets('settings survive a restart: a fresh controller reads them back',
      (tester) async {
    final h = await _pump(tester);
    expect(h.c.fitWidth, isFalse);
    expect(h.c.autoAdvanceOn, isTrue);
    h.c.setMode(ReaderMode.vertical);
    h.c.setFitWidth(true);
    h.c.setAutoAdvance(false);
    h.c.setVolumeKeys(true);
    h.c.setBrightness(0.3);
    await _pumpFor(tester, 3);
    await _leave(tester);
    await tester.pumpWidget(const SizedBox());

    final h2 = await _pump(tester, keepSaved: true);
    expect(h2.c.mode, ReaderMode.vertical);
    expect(h2.c.fitWidth, isTrue);
    expect(h2.c.autoAdvanceOn, isFalse);
    expect(h2.c.volumeKeysOn, isTrue);
    expect(h2.c.brightness, 0.3);
    await _leave(tester);
  });

  testWidgets(
      'next chapter keeps immersive mode and brightness; closing the last '
      'reader restores both', (tester) async {
    ReaderScreen.reset();
    final brightnessCalls = <String>[];
    final uiModes = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const brightnessChannel =
        MethodChannel('github.com/aaassseee/screen_brightness');
    messenger.setMockMethodCallHandler(brightnessChannel, (call) async {
      brightnessCalls.add(call.method);
      return call.method == 'getApplicationScreenBrightness' ? 0.5 : null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
        uiModes.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(brightnessChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final h = await _pump(tester);
    expect(h.c.useDimOverlay, isFalse);
    expect(uiModes, ['SystemUiMode.immersiveSticky']);
    expect(ReaderScreen.openCount, 1);

    h.c.openChapter(h.c.next!);
    await _pumpFor(tester, 10);
    final second = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
    expect(h.api.pageCalls.last, 'frieren/chapter-2');
    expect(ReaderScreen.openCount, 1);
    // The old reader closed without undoing what the new one set up.
    expect(uiModes.where((m) => m.contains('edgeToEdge')), isEmpty);
    expect(
        brightnessCalls, isNot(contains('resetApplicationScreenBrightness')));

    Get.back();
    await _pumpFor(tester, 10);
    expect(second.isClosed, isTrue);
    expect(ReaderScreen.openCount, 0);
    expect(uiModes.last, 'SystemUiMode.edgeToEdge');
    expect(
      brightnessCalls.where((m) => m == 'resetApplicationScreenBrightness'),
      hasLength(1),
    );
  });

  group('restyled chrome', () {
    testWidgets('top bar title and caption, and the page slider colours',
        (tester) async {
      await _pump(tester);
      final title = tester.widget<Text>(find.text('Frieren').first);
      expect(title.style!.fontFamily, KiroTokens.bodyFont);
      expect(title.style!.fontSize, 15);
      expect(title.style!.fontWeight, FontWeight.w600);
      final cap = tester.widget<Text>(find.text('Chapter 1').first);
      expect(cap.style!.fontFamily, KiroTokens.bodyFont);
      expect(cap.style!.fontSize, 12);
      expect(cap.style!.color, KiroTokens.onSurfaceVariant);
      final slider = tester
          .widget<Slider>(find.byKey(const ValueKey('reader-page-slider')));
      expect(slider.activeColor, KiroTokens.primary);
      expect(slider.thumbColor, KiroTokens.primary);
      expect(slider.inactiveColor, KiroTokens.surfaceContainerHighest);
      // The Kiro bars: 44 dp back and settings buttons.
      expect(tester.getSize(find.byTooltip('Back')), const Size(44, 44));
      expect(tester.getSize(find.byTooltip('Reader settings')),
          const Size(44, 44));
      await _leave(tester);
    });

    testWidgets('settings sheet uses KiroSheet, KiroSwitch and a primary check',
        (tester) async {
      final h = await _pump(tester);
      await tester.tap(find.byTooltip('Reader settings'));
      await _pumpFor(tester, 5);
      expect(find.byType(KiroSheetHandle), findsOneWidget);
      expect(find.text('Reader settings'), findsWidgets);
      expect(find.byType(KiroSwitch), findsWidgets);
      expect(find.byType(SwitchListTile), findsNothing);
      final check = tester.widget<Icon>(find.byIcon(Icons.check_rounded));
      // On the sheet, not over a page: tokens, not the reader's white.
      expect(check.color, KiroTokens.primary);
      final b = tester
          .widget<Slider>(find.byKey(const ValueKey('reader-brightness')));
      expect(b.activeColor, KiroTokens.primary);
      expect(b.thumbColor, KiroTokens.primary);
      expect(b.inactiveColor, KiroTokens.surfaceContainerHighest);
      // A switch still flips the same setting.
      final before = h.c.fitWidth;
      await tester.tap(find.byKey(const ValueKey('reader-switch-Fit width')));
      await _pumpFor(tester, 2);
      expect(h.c.fitWidth, !before);
      // A mode row still changes the mode.
      await tester.tap(
          find.text(MangaReaderController.modeLabels[ReaderMode.vertical]!));
      await _pumpFor(tester, 2);
      expect(h.c.mode, ReaderMode.vertical);
      expect(find.byType(KiroListRow), findsWidgets);
    });

    testWidgets('volume-keys subtitle is laid out in full at 360 wide',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const full = 'Volume down = next, up = back. Vertical mode scrolls '
          'about a screen.';
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(
              body: KiroListRow(
                  title: 'Volume keys turn pages',
                  subtitle: full,
                  subtitleMaxLines: 4,
                  trailing: KiroSwitch(value: true, onChanged: null)))));
      final box = tester.renderObject<RenderParagraph>(find.text(full));
      expect(box.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('chapter picker is an KiroSheet', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Chapters'));
      await _pumpFor(tester, 5);
      expect(find.byType(KiroSheetHandle), findsOneWidget);
      expect(find.text('Chapters (3)'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });
  });
}
