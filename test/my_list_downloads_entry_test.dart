import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/my_list_downloads_entry.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

import 'support/kiro_fonts.dart';

class _FakeDownloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;
  @override
  final progress = <String, double>{}.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DownloadItem _item(String key, DownloadStatus status) => DownloadItem(
      key: key,
      animeTitle: 'Frieren',
      animeDetailUrl: '/series/frieren',
      posterUrl: '',
      episodeTitle: 'The Journey',
      episodeLink: '/watch/$key',
      season: null,
      episodeNumber: 1,
      resolution: '720p',
      audioName: '',
      audioLang: '',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime(2026, 1, 1),
    );

List<DownloadItem> _done(int n) =>
    [for (var i = 0; i < n; i++) _item('d$i', DownloadStatus.done)];

Map<String, dynamic> _chapterRow(int i, String state) => {
      'id': 'frieren/chapter-$i',
      'slug': 'frieren',
      'title': 'Chapter $i',
      'number': i.toDouble(),
      'state': state,
      'error': null,
    };

/// The manga downloader over a box that already holds [states], one chapter
/// each. Page lists never answer, so a queued chapter stays on its way.
Future<MangaDownloads> _manga(List<String> states) async {
  final box = GetStorage(MangaDownloads.boxName);
  await box.erase();
  await box.write('titles', {
    'frieren': {'slug': 'frieren', 'title': 'Frieren', 'thumbnail': ''},
  });
  await box.write('chapters', {
    for (var i = 0; i < states.length; i++)
      'frieren/chapter-${i + 1}': _chapterRow(i + 1, states[i]),
  });
  final root = Directory.systemTemp.createTempSync('entry_manga');
  final service = MangaDownloads(
    box: box,
    root: () async => root,
    dio: Dio(),
    fetchPages: (_) => Completer<List<String>>().future,
  );
  service.onInit();
  return service;
}

Future<void> _pump(
  WidgetTester tester, {
  DownloadService? downloads,
  MangaDownloads? manga,
  VoidCallback? onTap,
  Size size = const Size(400, 800),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(GetMaterialApp(
    getPages: [
      GetPage(
          name: Routes.DOWNLOADS,
          page: () => const Scaffold(body: Text('the downloads page'))),
    ],
    home: Scaffold(
      body: Column(children: [
        MyListDownloadsEntry(downloads: downloads, manga: manga, onTap: onTap),
      ]),
    ),
  ));
  await tester.pump();
}

Finder get _subtitleText => find
    .descendant(
        of: find.byType(MyListDownloadsEntry), matching: find.byType(Text))
    .last;

/// The words under "Downloads", read as words: the row ties its last two
/// with a no-break space.
String _subtitle(WidgetTester tester) =>
    tester.widget<Text>(_subtitleText).data!.replaceAll('\u00A0', ' ');

/// The lines the subtitle is drawn on, and whether any of it was cut.
({List<String> lines, bool cut}) _drawn(WidgetTester tester) {
  final text = tester.widget<Text>(_subtitleText).data!;
  final paragraph = tester.renderObject<RenderParagraph>(_subtitleText);
  final lines = <double, StringBuffer>{};
  for (var i = 0; i < text.length; i++) {
    final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1));
    if (boxes.isEmpty) continue;
    lines.putIfAbsent(boxes.first.top, StringBuffer.new).write(text[i]);
  }
  return (
    lines: [
      for (final line in lines.values)
        line.toString().replaceAll('\u00A0', ' ').trim()
    ],
    cut: paragraph.didExceedMaxLines,
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_entry').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await GetStorage.init(MangaDownloads.boxName);
    // Instrument Sans, so a line is as wide here as it is on a phone. In
    // the test font every glyph is a square and nothing fits anywhere.
    await loadKiroFonts();
  });

  setUp(Get.reset);
  tearDown(Get.reset);

  group('downloadsEntrySubtitle', () {
    test('nothing saved, nothing running: the invitation', () {
      expect(downloadsEntrySubtitle(episodes: 0),
          'Save episodes to watch without internet');
      expect(downloadsEntrySubtitle(episodes: 0, chapters: 0, downloading: 0),
          'Save episodes to watch without internet');
    });

    test('some episodes saved', () {
      expect(downloadsEntrySubtitle(episodes: 12), '12 episodes saved');
      expect(downloadsEntrySubtitle(episodes: 1), '1 episode saved');
    });

    test('some saved and some running', () {
      expect(downloadsEntrySubtitle(episodes: 12, downloading: 2),
          '12 episodes saved · 2 downloading');
      expect(downloadsEntrySubtitle(episodes: 1, downloading: 1),
          '1 episode saved · 1 downloading');
    });

    test('nothing saved yet, but on its way', () {
      expect(
          downloadsEntrySubtitle(episodes: 0, downloading: 3), '3 downloading');
    });

    test('manga chapters are counted beside the episodes', () {
      expect(downloadsEntrySubtitle(episodes: 12, chapters: 5),
          '12 episodes · 5 chapters saved');
      expect(downloadsEntrySubtitle(episodes: 1, chapters: 1),
          '1 episode · 1 chapter saved');
    });

    test('chapters alone', () {
      expect(
          downloadsEntrySubtitle(episodes: 0, chapters: 5), '5 chapters saved');
      expect(downloadsEntrySubtitle(episodes: 0, chapters: 5, downloading: 1),
          '5 chapters saved · 1 downloading');
    });

    test('both kinds and running', () {
      expect(downloadsEntrySubtitle(episodes: 12, chapters: 5, downloading: 2),
          '12 episodes · 5 chapters saved · 2 downloading');
    });

    test(
        'only paused or failed downloads: says so, since the Downloads '
        'page is not empty', () {
      expect(
          downloadsEntrySubtitle(episodes: 0, unfinished: 3), '3 unfinished');
      expect(
          downloadsEntrySubtitle(episodes: 0, unfinished: 1), '1 unfinished');
      // Beside anything saved or running they are left out: the line
      // already says the page has something on it.
      expect(downloadsEntrySubtitle(episodes: 12, unfinished: 3),
          '12 episodes saved');
      expect(downloadsEntrySubtitle(episodes: 0, chapters: 5, unfinished: 3),
          '5 chapters saved');
      expect(downloadsEntrySubtitle(episodes: 0, downloading: 2, unfinished: 3),
          '2 downloading');
      expect(
          downloadsEntrySubtitle(
              episodes: 12, chapters: 5, downloading: 2, unfinished: 3),
          '12 episodes · 5 chapters saved · 2 downloading');
    });

    test('tied: the same words, the last two held on one line', () {
      const nb = '\u00A0';
      expect(downloadsEntrySubtitle(episodes: 0, tied: true),
          'Save episodes to watch without${nb}internet');
      expect(downloadsEntrySubtitle(episodes: 0, downloading: 3, tied: true),
          '3${nb}downloading');
      expect(downloadsEntrySubtitle(episodes: 0, unfinished: 3, tied: true),
          '3${nb}unfinished');
      expect(downloadsEntrySubtitle(episodes: 12, downloading: 2, tied: true),
          '12 episodes saved · 2${nb}downloading');
      expect(
          downloadsEntrySubtitle(
              episodes: 12, chapters: 5, downloading: 2, tied: true),
          '12 episodes · 5 chapters saved · 2${nb}downloading');
      // Nothing to tie: "saved" may go to the next line on its own.
      expect(downloadsEntrySubtitle(episodes: 12, chapters: 5, tied: true),
          '12 episodes · 5 chapters saved');
    });
  });

  group('DownloadsEntryCounts.of', () {
    test(
        'done is saved; queued, preparing and downloading are on their way; '
        'paused and failed are unfinished', () {
      final c = DownloadsEntryCounts.of([
        _item('a', DownloadStatus.done),
        _item('b', DownloadStatus.done),
        _item('c', DownloadStatus.queued),
        _item('d', DownloadStatus.fetching),
        _item('e', DownloadStatus.downloading),
        _item('f', DownloadStatus.paused),
        _item('g', DownloadStatus.failed),
      ]);
      expect(c.episodes, 2);
      expect(c.downloading, 3);
      expect(c.unfinished, 2);
      expect(c.chapters, 0);
      expect(c.running, isTrue);
    });

    test('the manga figures are added in', () {
      final c = DownloadsEntryCounts.of([_item('a', DownloadStatus.done)],
          chapters: 4, chaptersActive: 2, chaptersFailed: 3);
      expect(c.episodes, 1);
      expect(c.chapters, 4);
      expect(c.downloading, 2);
      expect(c.unfinished, 3);
    });

    test('only paused and failed: unfinished, and not running', () {
      final c = DownloadsEntryCounts.of([
        _item('a', DownloadStatus.paused),
        _item('b', DownloadStatus.failed),
      ], chaptersFailed: 1);
      expect(c.episodes, 0);
      expect(c.downloading, 0);
      expect(c.unfinished, 3);
      expect(c.running, isFalse);
    });

    test('nothing at all is not running', () {
      final c = DownloadsEntryCounts.of(const []);
      expect(c.episodes, 0);
      expect(c.unfinished, 0);
      expect(c.running, isFalse);
    });
  });

  group('MangaDownloads.chapterCounts', () {
    test('counts the index: saved, queued or downloading, and failed',
        () async {
      final manga = await _manga(['done', 'done', 'failed']);
      expect(manga.chapterCounts, (saved: 2, active: 0, failed: 1));

      // Queue the failed one again and a new one: both are on their way,
      // one of them downloading.
      manga.retry('frieren/chapter-3');
      manga.enqueue(
        MangaDetail(
            title: 'Frieren',
            thumbnail: '',
            status: '',
            genres: const [],
            chapters: const []),
        'frieren',
        [MangaChapter('frieren/chapter-4', 'Chapter 4', number: 4)],
      );
      expect(manga.chapterCounts, (saved: 2, active: 2, failed: 0));

      await manga.delete('frieren/chapter-3');
      await manga.delete('frieren/chapter-4');
      await manga.delete('frieren/chapter-1');
      expect(manga.chapterCounts, (saved: 1, active: 0, failed: 0));
    });
  });

  group('MyListDownloadsEntry', () {
    testWidgets('the row: mark, title, live subtitle, chevron, in the card',
        (tester) async {
      final fake = _FakeDownloads()..items.assignAll(_done(12));
      await _pump(tester, downloads: fake, onTap: () {});

      expect(find.text('Downloads'), findsOneWidget);
      expect(find.text('12 episodes saved'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      expect(find.byType(KiroSurfaceCard), findsOneWidget);
      expect(
          tester.widget<Text>(find.text('Downloads')).style, KiroText.titleMd);
      expect(tester.widget<Text>(find.text('12 episodes saved')).style!.color,
          KiroTokens.onSurfaceVariant);

      // The arrow in a 40 dp circle of the accent at 12%.
      final icon = tester.widget<Icon>(find.byIcon(Icons.download_rounded));
      expect(icon.color, KiroTokens.primary);
      final circle = tester.widget<DecoratedBox>(find
          .ancestor(
              of: find.byIcon(Icons.download_rounded),
              matching: find.byType(DecoratedBox))
          .first);
      final decoration = circle.decoration as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect(decoration.color, kKiroPrimarySoft);
      expect(tester.getSize(find.byWidget(circle)), const Size(40, 40));

      // Full width less the page gutters, and nothing running: no line.
      final card = tester.getRect(find.byType(KiroSurfaceCard));
      expect(card.left, 16);
      expect(card.right, 400 - 16);
      expect(find.byType(KiroProgressBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one tap target with a label; the tap calls back',
        (tester) async {
      final handle = tester.ensureSemantics();
      final fake = _FakeDownloads()..items.assignAll(_done(3));
      var taps = 0;
      await _pump(tester, downloads: fake, onTap: () => taps++);

      final label = find.bySemanticsLabel('Downloads. 3 episodes saved');
      expect(label, findsOneWidget);
      expect(
          tester.getSemantics(label),
          isSemantics(
              label: 'Downloads. 3 episodes saved',
              isButton: true,
              hasTapAction: true));

      // Anywhere on the row: its left end, its text and its chevron.
      await tester.tap(find.byIcon(Icons.download_rounded));
      await tester.tap(find.text('3 episodes saved'));
      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      expect(taps, 3);
      expect(find.byType(InkWell), findsOneWidget);
      handle.dispose();
    });

    testWidgets('by default the tap opens the Downloads page', (tester) async {
      await _pump(tester, downloads: _FakeDownloads());
      await tester.tap(find.byType(MyListDownloadsEntry));
      await tester.pumpAndSettle();
      expect(Get.currentRoute, Routes.DOWNLOADS);
      expect(find.text('the downloads page'), findsOneWidget);
    });

    testWidgets('with no downloader running it still shows, as the invitation',
        (tester) async {
      await _pump(tester, onTap: () {});
      expect(find.text('Downloads'), findsOneWidget);
      expect(_subtitle(tester), 'Save episodes to watch without internet');
      expect(find.byType(KiroProgressBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('finds the registered downloader on its own', (tester) async {
      final fake = _FakeDownloads()..items.assignAll(_done(2));
      Get.put<DownloadService>(fake);
      await _pump(tester, onTap: () {});
      expect(find.text('2 episodes saved'), findsOneWidget);
    });

    testWidgets('the subtitle and the line follow the downloads',
        (tester) async {
      final fake = _FakeDownloads();
      await _pump(tester, downloads: fake, onTap: () {});
      expect(_subtitle(tester), 'Save episodes to watch without internet');
      final resting = tester.getSize(find.byType(KiroSurfaceCard));

      // Two saved, one queued behind one that is being prepared.
      fake.items.assignAll([
        ..._done(2),
        _item('q', DownloadStatus.queued),
        _item('run', DownloadStatus.fetching),
      ]);
      await tester.pump();
      expect(_subtitle(tester), '2 episodes saved · 2 downloading');
      var bar = tester.widget<KiroProgressBar>(find.byType(KiroProgressBar));
      expect(bar.value, isNull, reason: 'no share yet: a moving line');
      expect(bar.height, 2);
      // The line lies over the card's foot; the card is no taller for it.
      expect(tester.getSize(find.byType(KiroSurfaceCard)), resting);
      final card = tester.getRect(find.byType(KiroSurfaceCard));
      final line = tester.getRect(find.byType(KiroProgressBar));
      expect(line.bottom, card.bottom - 1);
      expect(line.left, card.left + 1);
      expect(line.right, card.right - 1);
      // In a layer of its own: a moving line repaints that, not the card.
      expect(
          find.descendant(
              of: find.byType(KiroSurfaceCard),
              matching: find.ancestor(
                  of: find.byType(KiroProgressBar),
                  matching: find.byType(RepaintBoundary))),
          findsOneWidget);

      // The share the downloader publishes is the line's value.
      fake.progress['run'] = 0.4;
      await tester.pump();
      bar = tester.widget<KiroProgressBar>(find.byType(KiroProgressBar));
      expect(bar.value, 0.4);

      // Finished, and the queue is empty: saved, and the line is gone.
      fake.progress.clear();
      fake.items.assignAll(_done(4));
      await tester.pump();
      expect(_subtitle(tester), '4 episodes saved');
      expect(find.byType(KiroProgressBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'behind another tab the moving line asks for no frames, and moves '
        'again when My List is back', (tester) async {
      // The shell keeps My List built behind the other tabs (an
      // IndexedStack), and a hidden tab's tickers are not stopped for it.
      final fake = _FakeDownloads()
        ..items.assignAll([_item('run', DownloadStatus.fetching)]);
      Widget shell(int index) => GetMaterialApp(
            home: Scaffold(
              body: IndexedStack(index: index, children: [
                Column(children: [
                  MyListDownloadsEntry(downloads: fake, onTap: () {}),
                ]),
                const Text('another tab'),
              ]),
            ),
          );
      await tester.pumpWidget(shell(0));
      await tester.pump();
      expect(find.byType(KiroProgressBar), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 1,
          reason: 'on screen, the line moves');

      await tester.pumpWidget(shell(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(KiroProgressBar, skipOffstage: false), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0,
          reason: 'hidden, it is still');
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(shell(0));
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 1,
          reason: 'shown again, it moves again');
      expect(tester.takeException(), isNull);
    });

    testWidgets('saved manga chapters are counted in', (tester) async {
      final manga = (await tester.runAsync(() => _manga(['done', 'done'])))!;
      final fake = _FakeDownloads()..items.assignAll(_done(3));
      await _pump(tester, downloads: fake, manga: manga, onTap: () {});
      expect(_subtitle(tester), '3 episodes · 2 chapters saved');
      expect(find.byType(KiroProgressBar), findsNothing);
    });

    testWidgets('manga alone, with no episode downloader', (tester) async {
      final manga = (await tester.runAsync(() => _manga(['done'])))!;
      await _pump(tester, manga: manga, onTap: () {});
      expect(_subtitle(tester), '1 chapter saved');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'only paused and failed downloads: no invitation, the row says '
        'they are unfinished', (tester) async {
      final handle = tester.ensureSemantics();
      // What a launch leaves of a download the app was closed on, and a
      // chapter that failed.
      final manga = (await tester.runAsync(() => _manga(['failed'])))!;
      final fake = _FakeDownloads()
        ..items.assignAll([
          _item('p1', DownloadStatus.paused),
          _item('p2', DownloadStatus.paused),
          _item('f', DownloadStatus.failed),
        ]);
      await _pump(tester, downloads: fake, manga: manga, onTap: () {});
      expect(_subtitle(tester), '4 unfinished');
      expect(find.bySemanticsLabel('Downloads. 4 unfinished'), findsOneWidget);
      // Nothing is being fetched: no line.
      expect(find.byType(KiroProgressBar), findsNothing);

      // One is resumed: it is on its way, and the row says that instead.
      fake.items[0] = _item('p1', DownloadStatus.queued);
      await tester.pump();
      expect(_subtitle(tester), '1 downloading');
      expect(find.byType(KiroProgressBar), findsOneWidget);

      // Something saved: the unfinished ones are left out of the line.
      fake.items[0] = _item('p1', DownloadStatus.done);
      await tester.pump();
      expect(_subtitle(tester), '1 episode saved');
      expect(find.byType(KiroProgressBar), findsNothing);

      // All removed from the Downloads page: the invitation is true again.
      fake.items.clear();
      await tester.runAsync(() => manga.delete('frieren/chapter-1'));
      await tester.pump();
      expect(_subtitle(tester), 'Save episodes to watch without internet');
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('"N unfinished" is one whole line on every phone',
        (tester) async {
      final fake = _FakeDownloads()
        ..items.assignAll([
          for (var i = 0; i < 128; i++) _item('p$i', DownloadStatus.paused),
        ]);
      for (final (width, scale) in [
        (360.0, 1.0),
        (320.0, 1.0),
        (360.0, 1.3),
        (320.0, 1.3),
      ]) {
        await _pump(tester,
            downloads: fake,
            onTap: () {},
            size: Size(width, 720),
            textScale: scale);
        final drawn = _drawn(tester);
        expect(drawn.cut, isFalse, reason: '$width dp at ${scale}x');
        expect(drawn.lines, ['128 unfinished'],
            reason: '$width dp at ${scale}x');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'the invitation is whole on every phone: one line from 384 dp, two '
        'below, and at 1.3x text', (tester) async {
      const whole = ['Save episodes to watch without internet'];
      const broken = ['Save episodes to watch', 'without internet'];
      for (final (width, scale, lines) in [
        (411.0, 1.0, whole),
        (384.0, 1.0, whole),
        (360.0, 1.0, broken),
        (320.0, 1.0, broken),
        (411.0, 1.3, broken),
        (360.0, 1.3, broken),
        (320.0, 1.3, broken),
      ]) {
        await _pump(tester,
            downloads: _FakeDownloads(),
            onTap: () {},
            size: Size(width, 720),
            textScale: scale);
        final drawn = _drawn(tester);
        expect(drawn.cut, isFalse, reason: '$width dp at ${scale}x');
        expect(drawn.lines, lines, reason: '$width dp at ${scale}x');
        if (scale == 1.0) {
          // One line: the mark's 40 dp and the card's 12 dp padding, twice.
          // Two: the title's 20, 2, and two lines of 16, in that padding.
          expect(tester.getSize(find.byType(KiroSurfaceCard)).height,
              lines.length == 1 ? 64 : 78,
              reason: '$width dp');
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'a running line keeps its count on a narrow phone: the second line '
        'is the downloads', (tester) async {
      final manga = (await tester.runAsync(() => _manga(['done', 'done'])))!;
      final episodes = _FakeDownloads()
        ..items.assignAll([
          ..._done(128),
          _item('q', DownloadStatus.queued),
          _item('r', DownloadStatus.downloading),
        ]);
      // Episodes alone.
      for (final (width, scale, lines) in [
        (360.0, 1.0, ['128 episodes saved · 2 downloading']),
        (320.0, 1.0, ['128 episodes saved ·', '2 downloading']),
        (360.0, 1.3, ['128 episodes saved ·', '2 downloading']),
        (320.0, 1.3, ['128 episodes saved ·', '2 downloading']),
      ]) {
        await _pump(tester,
            downloads: episodes,
            onTap: () {},
            size: Size(width, 720),
            textScale: scale);
        final drawn = _drawn(tester);
        expect(drawn.cut, isFalse, reason: '$width dp at ${scale}x');
        expect(drawn.lines, lines, reason: '$width dp at ${scale}x');
        // The line at the card's foot is still on its hairline.
        expect(tester.getRect(find.byType(KiroProgressBar)).bottom,
            tester.getRect(find.byType(KiroSurfaceCard)).bottom - 1);
        expect(tester.takeException(), isNull);
      }

      // Both kinds saved and two on their way: the longest line there is.
      final both = _FakeDownloads()
        ..items.assignAll([
          ..._done(12),
          _item('q', DownloadStatus.queued),
          _item('r', DownloadStatus.downloading),
        ]);
      for (final (width, scale) in [
        (411.0, 1.0),
        (360.0, 1.0),
        (320.0, 1.0),
        (360.0, 1.3),
        (320.0, 1.3),
      ]) {
        await _pump(tester,
            downloads: both,
            manga: manga,
            onTap: () {},
            size: Size(width, 720),
            textScale: scale);
        expect(_subtitle(tester),
            '12 episodes · 2 chapters saved · 2 downloading');
        final drawn = _drawn(tester);
        expect(drawn.cut, isFalse, reason: '$width dp at ${scale}x');
        expect(drawn.lines.last, endsWith('2 downloading'),
            reason: '$width dp at ${scale}x');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('on a tablet it is a centred column, as the profile card is',
        (tester) async {
      await _pump(tester,
          downloads: _FakeDownloads(),
          onTap: () {},
          size: const Size(1164, 776));
      final card = tester.getRect(find.byType(KiroSurfaceCard));
      expect(card.width, lessThan(1164 - 48));
      expect(card.center.dx, closeTo(1164 / 2, 0.01));
      expect(tester.takeException(), isNull);
    });
  });
}
