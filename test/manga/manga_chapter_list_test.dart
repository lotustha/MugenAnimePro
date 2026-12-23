import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/chapter_list.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_detail_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

import 'fake_manga_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
// The chapter list of a long series: only the rows near the screen are
// built, and the range pills, the filter, the read marks, the download icons
// and the Continue row work as they do on a short one.

/// A chapter that counts how often its number is read. The sort reads every
/// chapter's number once; a row reads it only while it is built.
class _CountedChapter extends MangaChapter {
  _CountedChapter(super.id, super.title, {super.number});
  int numberReads = 0;

  @override
  double? get number {
    numberReads++;
    return super.number;
  }
}

MangaDetail _detail(int chapters, {MangaChapter Function(int n)? chapter}) =>
    MangaDetail(
      title: 'Frieren',
      thumbnail: '',
      status: 'Ongoing',
      genres: const [],
      // Newest first, as the server sends them.
      chapters: [
        for (var n = chapters; n >= 1; n--)
          chapter?.call(n) ??
              MangaChapter('c$n', 'Chapter $n',
                  number: n.toDouble(), date: DateTime.utc(2026, 9, 5, 10)),
      ],
    );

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

class _Harness {
  final FakeMangaApi api;
  final MangaDetailController c;
  final _RecordingDownloads? downloads;
  _Harness(this.api, this.c, this.downloads);
}

Future<_Harness> _pump(
  WidgetTester tester,
  MangaDetail detail, {
  MangaReads? reads,
  bool downloads = false,
  Map<String, MangaDlState> states = const {},
  // A window of this many dp instead of the phone's: the tablet's two panes.
  Size? size,
}) async {
  if (size == null) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
  } else {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
  }
  addTearDown(tester.view.reset);

  _RecordingDownloads? dl;
  if (downloads) {
    dl = Get.put<MangaDownloads>(_RecordingDownloads(), permanent: true)
        as _RecordingDownloads;
    for (final e in states.entries) {
      dl.status(e.key).value = e.value;
    }
  }
  final api = FakeMangaApi()
    ..readsData = reads
    ..detailFor = (_) => detail;
  Get.put<MangaApi>(api);
  final c = MangaDetailController(
    routeSlug: 'frieren',
    local: MangaLocal(box: GetStorage(MangaLocal.boxName)),
    signedIn: () => true,
    setTopic: (_, __) async {},
    genreRecs: (_) async => const [],
  );
  Get.put(c, tag: 'frieren');
  await tester.pumpWidget(GetMaterialApp(
    home: const MangaDetailView(slug: 'frieren'),
    getPages: [
      GetPage(
          name: Routes.READ_MANGA_PAGE,
          page: () => const Scaffold(body: Text('reader page'))),
    ],
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return _Harness(api, c, dl);
}

Finder _scrollable() => find
    .descendant(
        of: find.byType(CustomScrollView), matching: find.byType(Scrollable))
    .first;

final _header = find.byKey(const ValueKey('manga-chapters'));
final _rows = find.byType(MangaChapterTile, skipOffstage: false);

/// The horizontal row of range pills.
Finder _pillScrollable() => find
    .descendant(
        of: find.descendant(of: _header, matching: find.byType(ListView)),
        matching: find.byType(Scrollable))
    .first;

/// Scrolls [by] at a time until [target] is built, then onto the screen.
/// The frame after it lays the page out at the new offset.
Future<void> _scrollTo(WidgetTester tester, Finder target, double by,
    {Finder? scrollable}) async {
  await tester.scrollUntilVisible(target, by,
      scrollable: scrollable ?? _scrollable());
  await tester.pump();
}

/// Brings the chapter header (title, filter field, range pills) to the top.
Future<void> _toChapters(WidgetTester tester) =>
    _scrollTo(tester, _header, 300);

/// The chapter ids of the built rows, top to bottom.
List<String> _rowIds(WidgetTester tester) {
  double top(Element e) =>
      (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
  final rows = _rows.evaluate().toList()
    ..sort((a, b) => top(a).compareTo(top(b)));
  return [for (final e in rows) (e.widget as MangaChapterTile).chapter.id];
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
    await GetStorage.init(MangaDownloads.boxName);
  });

  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
    await GetStorage(MangaDownloads.boxName).erase();
  });
  tearDown(Get.reset);

  test('a chapter date reads as "Sep 5, 2026"', () {
    expect(mangaShortDate(DateTime(2026, 9, 5, 12)), 'Sep 5, 2026');
    expect(mangaShortDate(DateTime(2025, 12, 31, 12)), 'Dec 31, 2025');
  });

  group('a 1,000-chapter title', () {
    testWidgets('builds only the rows near the screen', (tester) async {
      await _pump(tester, _detail(1000));
      await _toChapters(tester);
      expect(find.text('1000'), findsWidgets); // the header's count
      expect(find.text('Chapter 1000'), findsOneWidget);
      // A screen of rows plus the scroll cache, never the range's hundred.
      expect(_rows.evaluate().length, inInclusiveRange(8, 29));
    });

    testWidgets(
        'typing a filter builds only the rows near the screen, and the '
        'field keeps its text and focus', (tester) async {
      await _pump(tester, _detail(1000));
      await _toChapters(tester);

      // 272 chapters have a 1 in their name.
      await tester.enterText(find.byType(TextField), '1');
      await tester.pump();
      expect(_rows.evaluate().length, inInclusiveRange(8, 29));
      expect(_rowIds(tester).take(3), ['c1000', 'c991', 'c981']);
      // The range pills give way to the matches.
      expect(find.widgetWithText(KiroPill, '1000–901'), findsNothing);

      await tester.enterText(find.byType(TextField), '19');
      await tester.pump();
      expect(_rowIds(tester).take(3), ['c919', 'c819', 'c719']);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, '19');
      expect(field.focusNode.hasFocus, isTrue);

      // The far end of the matches is reachable: the list scrolls to it.
      await _scrollTo(tester, find.text('Chapter 19'), 500);
      expect(find.text('Chapter 19'), findsOneWidget);
      expect(
          tester
              .widget<EditableText>(
                  find.byType(EditableText, skipOffstage: false))
              .controller
              .text,
          '19');

      await _scrollTo(tester, _header, -500);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text('No chapters match.'), findsOneWidget);
      expect(_rows, findsNothing);

      // Cleared: the pills and the range come back.
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(find.widgetWithText(KiroPill, '1000–901'), findsOneWidget);
      expect(_rowIds(tester).take(2), ['c1000', 'c999']);
    });

    testWidgets('range pills page through it, in both sort orders',
        (tester) async {
      await _pump(tester, _detail(1000));
      await _toChapters(tester);
      KiroPill pill(String label) =>
          tester.widget<KiroPill>(find.widgetWithText(KiroPill, label));

      expect(pill('1000–901').selected, isTrue);
      expect(pill('900–801').selected, isFalse);
      expect(_rowIds(tester).take(2), ['c1000', 'c999']);

      await tester.tap(find.widgetWithText(KiroPill, '900–801'));
      await tester.pump();
      expect(pill('900–801').selected, isTrue);
      expect(pill('1000–901').selected, isFalse);
      expect(_rowIds(tester).take(2), ['c900', 'c899']);
      expect(find.text('Chapter 1000'), findsNothing);

      // The last pill is a scroll away, and its range ends at chapter 1.
      await _scrollTo(tester, find.text('100–1'), 300,
          scrollable: _pillScrollable());
      await tester.tap(find.widgetWithText(KiroPill, '100–1'));
      await tester.pump();
      expect(_rowIds(tester).take(2), ['c100', 'c99']);
      await _scrollTo(tester, find.text('Chapter 1'), 500);
      expect(find.text('Chapter 1'), findsOneWidget);
      // Row 100 of the range is the last one: nothing of another range.
      expect(find.text('Chapter 101'), findsNothing);

      await _scrollTo(tester, _header, -500);
      await tester.tap(find.byTooltip('Newest first'));
      await tester.pump();
      expect(find.byTooltip('Oldest first'), findsOneWidget);
      await _scrollTo(tester, find.text('1–100'), -300,
          scrollable: _pillScrollable());
      expect(pill('1–100').selected, isTrue);
      expect(_rowIds(tester).take(2), ['c1', 'c2']);
    });

    testWidgets(
        'opens on the range of the chapter being read, with its Continue '
        'row and the read marks', (tester) async {
      await _pump(
        tester,
        _detail(1000),
        reads: const MangaReads(
          chapterIds: {'c499', 'c498'},
          last: MangaReadPosition(chapterId: 'c450', page: 6, totalPages: 23),
        ),
      );
      expect(find.text('Continue · Ch 450 · p 7'), findsOneWidget);
      await _toChapters(tester);
      expect(find.text('2/1000 read'), findsOneWidget);
      expect(_rowIds(tester).take(2), ['c500', 'c499']);
      expect(find.byKey(const ValueKey('read-tick-c499')), findsOneWidget);
      expect(find.byKey(const ValueKey('read-tick-c498')), findsOneWidget);
      expect(find.byKey(const ValueKey('read-tick-c500')), findsNothing);

      // Fifty rows down the same range.
      final bar = find.byKey(const ValueKey('continue-bar-c450'));
      await _scrollTo(tester, bar, 500);
      expect(bar, findsOneWidget);
      expect(
          tester
              .widget<Material>(find.byKey(const ValueKey('chapter-tile-c450')))
              .color,
          KiroTokens.surfaceContainer);
      expect(find.textContaining('Continue · Sep 5, 2026'), findsOneWidget);

      // Tapping it resumes at the saved page.
      await tester.tap(find.text('Chapter 450'));
      await tester.pumpAndSettle();
      expect(find.text('reader page'), findsOneWidget);
      expect((Get.arguments as Map)['chapterId'], 'c450');
      expect((Get.arguments as Map)['pageIndex'], 6);
    });

    testWidgets('rows carry their download state and queue on tap',
        (tester) async {
      final h = await _pump(tester, _detail(1000), downloads: true, states: {
        'c1000': MangaDlState.done,
        'c999': MangaDlState.failed(MangaDlError.pages),
      });
      await _toChapters(tester);
      expect(
          find.byKey(const ValueKey('chapter-dl-c1000-done')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('chapter-dl-c999-failed')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chapter-dl-c998-none')));
      await tester.pump();
      expect(h.downloads!.queued.single, ['c998']);

      // A row far down, built only once it is scrolled to, has its icon too.
      final far = find.byKey(const ValueKey('chapter-dl-c930-none'));
      expect(far, findsNothing);
      await _scrollTo(tester, far, 500);
      await tester.tap(far);
      await tester.pump();
      expect(h.downloads!.queued.last, ['c930']);
      expect(
          find.byKey(const ValueKey('manga-download-menu'),
              skipOffstage: false),
          findsOneWidget);
    });
  });

  testWidgets('reads arriving later tick their rows without sorting again',
      (tester) async {
    final counted = <int, _CountedChapter>{};
    final h = await _pump(
      tester,
      _detail(300,
          chapter: (n) => counted[n] =
              _CountedChapter('c$n', 'Chapter $n', number: n.toDouble())),
    );
    await _toChapters(tester);
    expect(_rowIds(tester).take(2), ['c300', 'c299']);
    expect(find.byKey(const ValueKey('read-tick-c299')), findsNothing);

    // Chapter 2 is in the last range and at neither end of it: no row and
    // no pill reads its number, only the sort does.
    final sorts = counted[2]!.numberReads;
    expect(sorts, greaterThan(0));
    h.c.reads.value = const MangaReads(chapterIds: {'c299'});
    await tester.pump();
    expect(find.byKey(const ValueKey('read-tick-c299')), findsOneWidget);
    expect(find.text('1/300 read'), findsOneWidget);
    expect(_rowIds(tester).take(2), ['c300', 'c299']);
    expect(counted[2]!.numberReads, sorts);
  });

  testWidgets('a reload with new chapters lists them', (tester) async {
    var n = 3;
    final h = await _pump(tester, _detail(3));
    h.api.detailFor = (_) => _detail(n);
    await _toChapters(tester);
    expect(_rowIds(tester), ['c3', 'c2', 'c1']);
    n = 5;
    await h.c.load();
    await tester.pump();
    expect(find.text('Latest · Ch 5'), findsOneWidget);
    expect(_rowIds(tester).take(2), ['c5', 'c4']);
  });

  group('on a tablet the list is the end pane', () {
    const upright = Size(776, 1242);
    const sideways = Size(1164, 776);
    // Past the 360 start pane, its hairline and the tablet gutter.
    const endLeft = 360.0 + 1 + 24;

    // The end pane's scroll view: the start pane has one of its own, first.
    Finder endScrollable() => find
        .descendant(
            of: find.byType(CustomScrollView).last,
            matching: find.byType(Scrollable))
        .first;

    for (final size in [upright, sideways]) {
      testWidgets(
          '${size.width.toInt()} wide: a 1,000-chapter title builds only '
          'the rows near the screen', (tester) async {
        await _pump(
          tester,
          _detail(1000),
          size: size,
          reads: const MangaReads(
            chapterIds: {'c499', 'c498'},
            last: MangaReadPosition(chapterId: 'c450', page: 6, totalPages: 23),
          ),
        );
        await _scrollTo(tester, _header, 300, scrollable: endScrollable());
        expect(find.text('2/1000 read'), findsOneWidget);
        // Opened on the range of the chapter being read.
        expect(_rowIds(tester).take(2), ['c500', 'c499']);
        expect(find.byKey(const ValueKey('read-tick-c499')), findsOneWidget);
        // A screen of rows plus the scroll cache, never the range's hundred.
        expect(_rows.evaluate().length, inInclusiveRange(8, 40));

        await tester.enterText(find.byType(TextField), '19');
        await tester.pump();
        expect(_rowIds(tester).take(3), ['c919', 'c819', 'c719']);
        expect(_rows.evaluate().length, inInclusiveRange(8, 40));
        final field = tester.widget<EditableText>(find.byType(EditableText));
        expect(field.controller.text, '19');
        expect(field.focusNode.hasFocus, isTrue);

        // Fifty rows down its range, the Continue row.
        await tester.enterText(find.byType(TextField), '');
        await tester.pump();
        final bar = find.byKey(const ValueKey('continue-bar-c450'));
        await _scrollTo(tester, bar, 500, scrollable: endScrollable());
        expect(bar, findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          '${size.width.toInt()} wide: rows start at the gutter of the pane '
          'and are no wider than a reading column', (tester) async {
        await _pump(tester, _detail(3), size: size, downloads: true);
        await tester.fling(endScrollable(), const Offset(0, -20000), 5000);
        await tester.pumpAndSettle();
        final rect =
            tester.getRect(find.byKey(const ValueKey('chapter-tile-c1')));
        expect(rect.left, endLeft);
        // To the pane's far gutter, or 640 where the pane is wider.
        final width = (size.width - endLeft - 24).clamp(0.0, 640.0).toDouble();
        expect(rect.width, closeTo(width, 0.01));
        expect(rect.height, 56);
        final header = tester.getRect(_header);
        expect(header.left, endLeft);
        expect(header.width, closeTo(width, 0.01));
        expect(
            tester.getRect(find.byKey(const ValueKey('chapter-tile-c3'))).top,
            header.bottom);
        // The row's own controls are inside it.
        expect(
            tester
                .getRect(find.byKey(const ValueKey('chapter-dl-c1-none')))
                .right,
            lessThanOrEqualTo(rect.right));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the page keeps its gutters and ends under the last row',
      (tester) async {
    await _pump(tester, _detail(3));
    await tester.fling(_scrollable(), const Offset(0, -20000), 5000);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('chapter-tile-c1'));
    final rect = tester.getRect(row);
    final screen = tester.view.physicalSize / 2.75;
    expect(rect.left, 16);
    expect(rect.right, closeTo(screen.width - 16, 0.01));
    expect(rect.height, 56);
    // 24 under the list, then the page's 72 of clearance.
    expect(screen.height - rect.bottom, closeTo(24 + 72, 0.01));
    final header = tester.getRect(_header);
    expect(header.left, 16);
    expect(tester.getRect(find.byKey(const ValueKey('chapter-tile-c3'))).top,
        header.bottom);
  });
}
