import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_detail_view.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/chapter_list.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/readlist_sheet.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';

import 'fake_manga_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The detail payload Suraj's `/manga/detail` sends: chapters as a bare
/// list, newest first.
Map<String, dynamic> _json({
  int chapters = 3,
  String? reason,
  String? description,
  String? type,
  int? year,
  String? canonicalSlug,
}) =>
    {
      'title': 'Frieren',
      'title_alter': '葬送のフリーレン',
      'thumbnail': '',
      'status': 'Ongoing',
      'genres': [
        {'name': 'Fantasy'},
        {'name': 'Adventure'},
      ],
      'chapters': reason == null
          ? [
              for (var n = chapters; n >= 1; n--)
                {
                  'id': 'c$n',
                  'number': '$n',
                  'date': '2026-09-${(n % 28 + 1).toString().padLeft(2, '0')}'
                      'T10:00:00.000Z',
                },
            ]
          : {'all_chapters': const [], 'unavailable_reason': reason},
      if (description != null) 'description': description,
      if (type != null) 'type': type,
      if (year != null) 'year': year,
      if (canonicalSlug != null) 'canonicalSlug': canonicalSlug,
    };

MangaCard _rec(String slug) => MangaCard(
    id: slug, slug: slug, title: 'Rec $slug', thumbnail: '', status: '');

ReadlistEntry _entry(String slug,
        {String status = 'reading', int? score, bool notify = true}) =>
    ReadlistEntry(
        mangaId: slug,
        title: 'Frieren',
        thumbnail: '',
        genres: const [],
        status: status,
        chaptersRead: 1,
        totalChapters: 3,
        score: score,
        notify: notify);

class _Harness {
  final FakeMangaApi api;
  final MangaLocal local;
  final MangaDetailController c;
  final List<String> topics;
  _Harness(this.api, this.local, this.c, this.topics);
}

Future<_Harness> _pump(
  WidgetTester tester,
  Map<String, dynamic>? json, {
  Object? detailError,
  MangaReads? reads,
  List<ReadlistEntry> readlist = const [],
  bool signedIn = true,
  Map<String, Object> local = const {},
  Future<List<MangaCard>> Function(List<String> genres)? genreRecs,
  List<MangaCard> recs = const [],
  void Function(FakeMangaApi api)? setUp,
  // A window of this many dp instead of the phone's: the tablet layouts.
  Size? size,
  double textScale = 1,
}) async {
  if (size == null) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
  } else {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
  }
  addTearDown(tester.view.reset);

  final box = GetStorage(MangaLocal.boxName);
  for (final e in local.entries) {
    await box.write(e.key, e.value);
  }
  final api = FakeMangaApi()
    ..readsData = reads
    ..readlistEntries = readlist
    ..searchByGenres = {'Adventure,Fantasy': recs}
    ..detailFor = (slug) {
      if (detailError != null) throw detailError;
      return MangaDetail.fromJson(json!);
    };
  setUp?.call(api);
  Get.put<MangaApi>(api);
  final mangaLocal = MangaLocal(box: box);
  final topics = <String>[];
  final c = MangaDetailController(
    routeSlug: 'frieren',
    local: mangaLocal,
    signedIn: () => signedIn,
    setTopic: (topic, on) async => topics.add('${on ? '+' : '-'}$topic'),
    genreRecs: genreRecs,
  );
  Get.put(c, tag: 'frieren');
  await tester.pumpWidget(GetMaterialApp(
    builder: textScale == 1
        ? null
        : (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
    home: const MangaDetailView(slug: 'frieren'),
    getPages: [
      GetPage(
          name: Routes.LOGIN,
          page: () => const Scaffold(body: Text('login page'))),
      GetPage(
          name: Routes.MANGA_BROWSE,
          page: () => const Scaffold(body: Text('browse page'))),
      GetPage(
          name: Routes.READ_MANGA_PAGE,
          page: () => const Scaffold(body: Text('reader page'))),
    ],
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return _Harness(api, mangaLocal, c, topics);
}

/// Lets AppNotice's own timers run out so the test ends without pending ones.
Future<void> _drainNotices(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pump(const Duration(seconds: 1));
}

Finder _scrollable() => find
    .descendant(
        of: find.byType(CustomScrollView), matching: find.byType(Scrollable))
    .first;

const _phone = Size(390, 844);
const _phoneSideways = Size(832, 384);
const _tabletUpright = Size(776, 1242);
const _tabletSideways = Size(1164, 776);

/// A tablet window too short for the start pane: split screen, or the
/// keyboard up.
const _tabletShort = Size(1164, 600);

const _tablets = {'upright': _tabletUpright, 'sideways': _tabletSideways};

/// The start pane of the tablet page, and where the end pane's content
/// starts: past the pane, the hairline and the tablet gutter.
const _startWidth = 360.0;
const _endLeft = _startWidth + 1 + 24;

/// The overflow the shared kit has at twice the text size on every page it
/// is on, and that is not this page's to fix: the app bar lays out a line
/// for its title even when it is empty.
const _kitOverflows = ['page_app_bar.dart'];

/// The layout errors reported while [body] runs, less [_kitOverflows].
Future<List<String>> _layoutErrors(Future<void> Function() body) async {
  final reported = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = reported.add;
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return [
    for (final e in reported.map((d) => d.toString()))
      if (!_kitOverflows.any(e.contains)) e,
  ];
}

/// Lays the page out again in a window of [size]: the tablet was turned, or
/// its window resized.
Future<void> _resize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

final _cover = find.byKey(const ValueKey('manga-detail-cover'));
final _chapters = find.byKey(const ValueKey('manga-chapters'));

/// The two scroll views of the tablet page: the start pane's, then the end
/// pane's, which is the page's own.
Finder _startScrollable() => find
    .descendant(
        of: find.byType(CustomScrollView).first,
        matching: find.byType(Scrollable))
    .first;

Finder _endScrollable() => find
    .descendant(
        of: find.byType(CustomScrollView).last,
        matching: find.byType(Scrollable))
    .first;

ScrollPosition _position(WidgetTester tester, Finder scrollable) =>
    tester.state<ScrollableState>(scrollable).position;

/// Brings the chapter header to the screen in the end pane and lays the rows
/// out at the new offset.
Future<void> _toChapters(WidgetTester tester) async {
  await tester.scrollUntilVisible(_chapters, 300, scrollable: _endScrollable());
  await tester.pump();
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

  group('loading', () {
    testWidgets(
        'the tapped card\'s title and cover, a back button and bars; then '
        'the page fades in', (tester) async {
      MangaSeed.put('frieren', title: 'Frieren from the card', thumbnail: '');
      addTearDown(MangaSeed.clear);
      final gate = Completer<void>();
      await _pump(tester, _json(), setUp: (api) => api.detailGate = gate);
      expect(find.byKey(const ValueKey('manga-detail-skeleton')),
          findsOneWidget);
      expect(find.text('Frieren from the card'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);

      gate.complete();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('manga-detail-skeleton')),
          findsNothing);
      expect(find.text('Frieren'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no seed: bars where the title goes, nothing made up',
        (tester) async {
      final gate = Completer<void>();
      await _pump(tester, _json(), setUp: (api) => api.detailGate = gate);
      expect(find.byKey(const ValueKey('manga-detail-skeleton')),
          findsOneWidget);
      expect(find.text('Frieren'), findsNothing);
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });

    test('the seed keeps the newest few titles', () {
      addTearDown(MangaSeed.clear);
      for (var i = 0; i < 30; i++) {
        MangaSeed.put('s$i', title: 'T$i');
      }
      expect(MangaSeed.of('s0'), isNull);
      expect(MangaSeed.of('s29')?.title, 'T29');
      MangaSeed.put('blank', title: ' ', thumbnail: '');
      expect(MangaSeed.of('blank'), isNull);
    });
  });

  group('You may also like', () {
    testWidgets('lists genre picks minus the title itself', (tester) async {
      await _pump(tester, _json(canonicalSlug: 'mp-1'), recs: [
        _rec('frieren'),
        _rec('mp-1'),
        _rec('a'),
        _rec('b'),
        _rec('c'),
      ]);
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-also-like')), 300,
          scrollable: _scrollable());
      expect(find.text('You may also like'), findsOneWidget);
      expect(find.text('Rec a'), findsOneWidget);
      expect(find.text('Rec frieren'), findsNothing);
      expect(find.text('Rec mp-1'), findsNothing);
    });

    testWidgets('offers a retry when its search failed', (tester) async {
      var calls = 0;
      await _pump(tester, _json(), genreRecs: (genres) async {
        calls++;
        if (calls == 1) throw const MangaApiException(429, 'slow down');
        return [_rec('a'), _rec('b'), _rec('c')];
      });
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-also-like-retry')), 300,
          scrollable: _scrollable());
      expect(find.text('You may also like'), findsNothing);
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('manga-also-like-retry')),
          matching: find.text('Retry')));
      await tester.pump();
      await tester.pump();
      expect(calls, 2);
      expect(find.byKey(const ValueKey('manga-also-like-retry')), findsNothing);
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-also-like')), 300,
          scrollable: _scrollable());
      expect(find.text('Rec a'), findsOneWidget);
    });

    testWidgets('hides with too few picks', (tester) async {
      await _pump(tester, _json(),
          recs: [_rec('frieren'), _rec('a'), _rec('b')]);
      await tester.fling(_scrollable(), const Offset(0, -20000), 5000);
      await tester.pumpAndSettle();
      expect(find.text('Chapter 1'), findsWidgets); // really at the bottom
      expect(find.byKey(const ValueKey('manga-also-like')), findsNothing);
    });

    testWidgets('shares the live manga home cache instead of searching again',
        (tester) async {
      final h = await _pump(tester, _json(), setUp: (api) {
        // The manga home searched these genres earlier this session.
        final home = MangaHomeController(api: api);
        Get.put(home);
      });
      // The detail's own load happened during _pump, through the home's
      // cache: one search, made by the home controller for the detail.
      expect(h.api.searchCalls, ['Adventure,Fantasy']);
      await Get.find<MangaHomeController>().genreRecs(['Fantasy', 'Adventure']);
      expect(h.api.searchCalls, ['Adventure,Fantasy']); // cached
    });
  });

  group('restyle', () {
    testWidgets('title is the Mugen Pro headline-lg; buttons are the Mugen Pro ones',
        (tester) async {
      final h = await _pump(tester, _json());
      final title = find.byWidgetPredicate(
          (w) => w is Text && w.data == 'Frieren' && w.style?.fontSize == 24);
      expect(title, findsOneWidget);
      final style = tester.widget<Text>(title).style!;
      expect(style.fontFamily, KiroTokens.displayFont);
      expect(style.fontWeight, FontWeight.w700);

      expect(find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'),
          findsOneWidget);
      expect(find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 3'),
          findsOneWidget);
      await tester
          .tap(find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'));
      await tester.pumpAndSettle();
      expect(h.local.lastChapter('frieren'), 'c1');
    });

    testWidgets('latest button still reads the latest chapter', (tester) async {
      final h = await _pump(tester, _json());
      await tester
          .tap(find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 3'));
      await tester.pumpAndSettle();
      expect(h.local.lastChapter('frieren'), 'c3');
    });

    testWidgets('genres are filled pills that browse; status is display-only',
        (tester) async {
      await _pump(tester, _json());
      final genre =
          tester.widget<KiroPill>(find.widgetWithText(KiroPill, 'Fantasy'));
      expect(genre.filled, isTrue);
      final status =
          tester.widget<KiroPill>(find.widgetWithText(KiroPill, 'Ongoing'));
      expect(status.filled, isTrue);
      expect(status.onTap, isNull);
      await tester.tap(find.widgetWithText(KiroPill, 'Fantasy'));
      await tester.pumpAndSettle();
      expect(find.text('browse page'), findsOneWidget);
      expect((Get.arguments as Map)['genre'], 'Fantasy');
    });

    testWidgets('chapter rows: number column, textMuted tick, continue bar',
        (tester) async {
      await _pump(
        tester,
        _json(chapters: 5),
        reads: const MangaReads(
          chapterIds: {'c1', 'c2'},
          last: MangaReadPosition(chapterId: 'c3', page: 6, totalPages: 23),
        ),
      );
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('read-tick-c1')), 300,
          scrollable: _scrollable());
      final tick =
          tester.widget<Icon>(find.byKey(const ValueKey('read-tick-c1')));
      expect(tick.color, KiroTokens.onSurfaceVariant);
      expect(tick.icon, Icons.check_rounded);
      final num = tester.widget<Text>(find.descendant(
          of: find.byType(MangaChapterTile).first, matching: find.text('5')));
      expect(num.style!.fontSize, 16);
      expect(num.style!.fontWeight, FontWeight.w600);
      expect(num.style!.color, KiroTokens.onSurfaceVariant);

      final bar = find.byKey(const ValueKey('continue-bar-c3'));
      expect(bar, findsOneWidget);
      expect(tester.widget<Container>(bar).color, KiroTokens.primary);
      expect(tester.getSize(bar).width, 3);
      expect(find.byKey(const ValueKey('continue-bar-c4')), findsNothing);
      final fill = tester
          .widget<Material>(find.byKey(const ValueKey('chapter-tile-c3')));
      expect(fill.color, KiroTokens.surfaceContainer);
    });

    testWidgets('range tabs are FilterPills', (tester) async {
      await _pump(tester, _json(chapters: 150));
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-chapters')), 300,
          scrollable: _scrollable());
      await tester.pump();
      expect(find.widgetWithText(KiroPill, '150–51'), findsOneWidget);
    });

    testWidgets('the readlist sheet is an KiroSheet', (tester) async {
      await _pump(tester, _json());
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-readlist-button')), 100,
          scrollable: _scrollable());
      await tester.tap(find.byKey(const ValueKey('manga-readlist-button')));
      await tester.pumpAndSettle();
      expect(find.byType(KiroSheetHandle), findsOneWidget);
      expect(find.byKey(const ValueKey('readstatus-reading')), findsOneWidget);
    });
  });

  group('MangaDetailView', () {
    testWidgets('shows identity, status, genres and a start CTA',
        (tester) async {
      await _pump(tester, _json());
      expect(find.text('Frieren'), findsWidgets);
      expect(find.text('葬送のフリーレン'), findsOneWidget);
      expect(find.text('Ongoing'), findsOneWidget);
      expect(find.text('Fantasy'), findsOneWidget);
      expect(find.textContaining('3 chapters'), findsOneWidget);
      // Nothing read yet → start at the LOWEST chapter, not the list head.
      expect(find.text('Start reading · Ch 1'), findsOneWidget);
      expect(find.text('Latest · Ch 3'), findsOneWidget);
      expect(find.text('Readlist'), findsOneWidget);
      expect(find.text('Comments'), findsOneWidget);
    });

    testWidgets('an adult title carries the 18+ banner; a tap opens Settings',
        (tester) async {
      var opened = 0;
      mangaOpenAdultSettingsOverride = () => opened++;
      addTearDown(() => mangaOpenAdultSettingsOverride = null);
      await _pump(tester, {..._json(), 'isAdult': true});
      final banner = find.byKey(const ValueKey('manga-adult-banner'));
      expect(banner, findsOneWidget);
      expect(find.text('Adult content (18+)'), findsOneWidget);
      await tester.tap(banner);
      expect(opened, 1);
    });

    testWidgets('no banner when the server does not mark the title adult',
        (tester) async {
      await _pump(tester, _json());
      expect(find.byKey(const ValueKey('manga-adult-banner')), findsNothing);
    });

    testWidgets('type and year chips plus a collapsible synopsis',
        (tester) async {
      await _pump(
          tester,
          _json(
              type: 'manhwa',
              year: 2018,
              description: List.filled(40, 'A long story.').join(' ')));
      expect(find.textContaining('Manhwa  ·  2018'), findsOneWidget);
      expect(find.text('Synopsis'), findsOneWidget);
      final synopsis = find.byKey(const ValueKey('manga-synopsis'));
      expect(tester.widget<Text>(synopsis).maxLines, 4);
      await tester.tap(find.text('More'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Text>(synopsis).maxLines, isNull);
      expect(find.text('Less'), findsOneWidget);
    });

    testWidgets(
        'readlist button reflects the saved status, keyed by the '
        'canonical slug', (tester) async {
      await _pump(tester, _json(canonicalSlug: 'mp-1'),
          readlist: [_entry('mp-1', status: 'on_hold')]);
      expect(find.text('On hold'), findsOneWidget);
      expect(find.text('Readlist'), findsNothing);
    });

    testWidgets('server reads tick finished chapters and resume mid-page',
        (tester) async {
      await _pump(
        tester,
        _json(chapters: 5),
        reads: const MangaReads(
          chapterIds: {'c1', 'c2'},
          last: MangaReadPosition(chapterId: 'c3', page: 6, totalPages: 23),
        ),
      );
      // page is 0-based on the wire → shown as p 7.
      expect(find.text('Continue · Ch 3 · p 7'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('read-tick-c1')), 300,
          scrollable: _scrollable());
      expect(find.byKey(const ValueKey('read-tick-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('read-tick-c2')), findsOneWidget);
      expect(find.byKey(const ValueKey('read-tick-c4')), findsNothing);
      expect(find.text('2/5 read'), findsOneWidget);
    });

    testWidgets('falls back to the local position, then the last chapter',
        (tester) async {
      await _pump(tester, _json(chapters: 4), local: {
        'manga_last_chapter_frieren': 'c2',
        'manga_last_pos_frieren': {
          'chapterId': 'c3',
          'page': 4,
          'totalPages': 20
        },
      });
      expect(find.text('Continue · Ch 3 · p 5'), findsOneWidget);
    });

    testWidgets('falls back to the local last-chapter hint', (tester) async {
      await _pump(tester, _json(chapters: 4),
          local: {'manga_last_chapter_frieren': 'c2'});
      expect(find.text('Continue · Ch 2'), findsOneWidget);
    });

    testWidgets('tapping a chapter records it locally and opens the reader',
        (tester) async {
      final h = await _pump(tester, _json(chapters: 3));
      await tester.tap(find.text('Latest · Ch 3'));
      await tester.pumpAndSettle();
      expect(find.text('reader page'), findsOneWidget);
      expect(h.local.lastChapter('frieren'), 'c3');
      expect(Get.arguments, isA<Map>());
      expect((Get.arguments as Map)['chapterId'], 'c3');
      expect((Get.arguments as Map)['slug'], 'frieren');
    });

    testWidgets('chapter list sorts and filters', (tester) async {
      await _pump(tester, _json(chapters: 12));
      final list = find.byKey(const ValueKey('manga-chapters'));
      await tester.scrollUntilVisible(list, 300, scrollable: _scrollable());
      // The rows are built as they come near the screen: lay the page out
      // at the new offset before looking for them.
      await tester.pump();

      // Newest first by default.
      final first = tester.getTopLeft(find.text('Chapter 12')).dy;
      final last = tester.getTopLeft(find.text('Chapter 11')).dy;
      expect(first, lessThan(last));

      await tester.tap(find.byTooltip('Newest first'));
      await tester.pump();
      expect(find.byTooltip('Oldest first'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '7');
      await tester.pump();
      expect(find.text('Chapter 7'), findsOneWidget);
      expect(find.text('Chapter 8'), findsNothing);
    });

    testWidgets('long series page in ranges of 100', (tester) async {
      await _pump(tester, _json(chapters: 250));
      await tester.scrollUntilVisible(find.text('250–151'), 300,
          scrollable: _scrollable());
      expect(find.text('250–151'), findsOneWidget);
      expect(find.text('50–1'), findsOneWidget);
    });

    testWidgets('licensed titles explain the empty list', (tester) async {
      await _pump(tester, _json(reason: 'licensed_external'));
      expect(find.textContaining('officially licensed'), findsOneWidget);
      expect(find.textContaining('Start reading'), findsNothing);
    });

    testWidgets('a title the server refuses explains itself, no retry',
        (tester) async {
      await _pump(tester, null,
          detailError:
              const MangaApiException(404, 'unavailable', unavailable: true));
      expect(find.byKey(const ValueKey('manga-no-chapters')), findsOneWidget);
      expect(find.textContaining('This title isn’t available on Mugen Pro. '),
          findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a failed load offers a retry', (tester) async {
      var fail = true;
      final h = await _pump(tester, _json(), setUp: (api) {
        api.detailFor = (_) {
          if (fail) throw const MangaApiException(502, 'down');
          return MangaDetail.fromJson(_json());
        };
      });
      // The shared manga retry draws the Kiro error card inside Kiro.
      expect(find.byType(KiroHomeError), findsOneWidget);
      expect(find.text('Couldn’t load this manga'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Start reading · Ch 1'), findsOneWidget);
      expect(h.api.detailCalls, ['frieren', 'frieren']);
    });
  });

  group('a tablet has two panes', () {
    for (final MapEntry(key: held, value: size) in _tablets.entries) {
      testWidgets('$held: the title and its actions beside what is read',
          (tester) async {
        await _pump(
          tester,
          _json(
              chapters: 12,
              type: 'manhwa',
              year: 2018,
              description: List.filled(60, 'A long story.').join(' ')),
          size: size,
          readlist: [_entry('frieren', score: 4)],
          recs: [_rec('a'), _rec('b'), _rec('c')],
        );
        expect(tester.takeException(), isNull);
        // The banner is a phone device: a plain bar across both panes.
        expect(find.byType(SliverAppBar), findsNothing);
        final bar = tester.getRect(find.byType(KiroPageAppBar));
        expect(bar.left, 0);
        expect(bar.top, 0);
        expect(bar.width, size.width);
        expect(
            find.descendant(
                of: find.byType(KiroPageAppBar),
                matching: find.byTooltip('Share')),
            findsOneWidget);
        final panes = find.byType(TwoPane);
        expect(tester.widget<TwoPane>(panes).startWidth, _startWidth);
        expect(tester.getRect(panes).top, bar.bottom);
        expect(tester.getRect(panes).width, size.width);

        // Start: cover, title, facts, Read, Readlist / Comments / Share and
        // the readlist extras.
        final title = find.byWidgetPredicate(
            (w) => w is Text && w.data == 'Frieren' && w.style?.fontSize == 24);
        final start = <Finder>[
          _cover,
          title,
          find.widgetWithText(KiroPill, 'Ongoing'),
          find.byType(MetaLine),
          find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'),
          find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 12'),
          find.byKey(const ValueKey('manga-readlist-button')),
          find.byKey(const ValueKey('manga-comments-button')),
          find.text('Share'),
          find.byType(ReadlistExtras),
        ];
        for (final f in start) {
          expect(f, findsOneWidget, reason: '$f');
          final rect = tester.getRect(f);
          expect(rect.left, greaterThanOrEqualTo(24), reason: '$f');
          expect(rect.right, lessThanOrEqualTo(_startWidth - 24),
              reason: '$f is in the start pane');
        }
        expect(find.textContaining('Manhwa  ·  2018'), findsOneWidget);
        // The status sits under the title's first letter, not in the middle
        // of the pane.
        expect(
            tester.getRect(find.widgetWithText(KiroPill, 'Ongoing')).left, 24);
        // Down the pane in that order, the two Read buttons one over the
        // other: side by side they would not fit their labels.
        final read = tester.getRect(
            find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'));
        final latest = tester.getRect(
            find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 12'));
        expect(tester.getRect(_cover).bottom,
            lessThanOrEqualTo(tester.getRect(title).top));
        expect(tester.getRect(title).bottom, lessThanOrEqualTo(read.top));
        expect(read.width, _startWidth - 48);
        expect(latest.width, _startWidth - 48);
        expect(read.bottom, lessThanOrEqualTo(latest.top));
        expect(
            latest.bottom,
            lessThanOrEqualTo(tester
                .getRect(find.byKey(const ValueKey('manga-readlist-button')))
                .top));

        // End: genres, synopsis, the chapter list, "You may also like".
        final synopsis = find.byKey(const ValueKey('manga-synopsis'));
        final end = <Finder>[
          find.widgetWithText(KiroPill, 'Fantasy'),
          find.text('Synopsis'),
          synopsis,
          _chapters,
          find.byType(MangaChapterTile).first,
        ];
        for (final f in end) {
          expect(f, findsOneWidget, reason: '$f');
          final rect = tester.getRect(f);
          expect(rect.left, greaterThanOrEqualTo(_endLeft), reason: '$f');
          // No wider than a reading column, and inside the gutter.
          expect(rect.right, lessThanOrEqualTo(size.width - 24), reason: '$f');
          expect(rect.width, lessThanOrEqualTo(kColumnMaxWidth), reason: '$f');
        }
        expect(tester.getRect(synopsis).left, _endLeft);
        expect(tester.getRect(_chapters).left, _endLeft);
        // The genres side by side from the start of the column.
        final fantasy =
            tester.getRect(find.widgetWithText(KiroPill, 'Fantasy'));
        final adventure =
            tester.getRect(find.widgetWithText(KiroPill, 'Adventure'));
        expect(fantasy.left, _endLeft);
        expect(adventure.top, fantasy.top);
        expect(adventure.left, fantasy.right + 8);
        expect(tester.getRect(find.widgetWithText(KiroPill, 'Fantasy')).bottom,
            lessThanOrEqualTo(tester.getRect(find.text('Synopsis')).top));
        expect(tester.getRect(synopsis).bottom,
            lessThanOrEqualTo(tester.getRect(_chapters).top));

        await tester.scrollUntilVisible(
            find.byKey(const ValueKey('manga-also-like')), 300,
            scrollable: _endScrollable());
        final rail = tester.getRect(find.byType(MangaRail));
        expect(rail.left, _startWidth + 1);
        expect(rail.right, size.width);
        expect(tester.getRect(find.text('You may also like')).left, _endLeft);
        expect(tester.getRect(find.text('Rec a')).left,
            greaterThanOrEqualTo(_endLeft));
      });

      testWidgets('$held: the chapter list sorts, filters and ticks',
          (tester) async {
        await _pump(
          tester,
          _json(chapters: 12),
          size: size,
          reads: const MangaReads(
            chapterIds: {'c11', 'c10'},
            last: MangaReadPosition(chapterId: 'c9', page: 6, totalPages: 23),
          ),
        );
        // page is 0-based on the wire: shown as p 7, in the start pane.
        expect(tester.getRect(find.text('Continue · Ch 9 · p 7')).right,
            lessThan(_startWidth));
        await _toChapters(tester);
        expect(find.text('2/12 read'), findsOneWidget);
        expect(find.byKey(const ValueKey('read-tick-c11')), findsOneWidget);
        expect(find.byKey(const ValueKey('read-tick-c10')), findsOneWidget);
        expect(find.byKey(const ValueKey('read-tick-c12')), findsNothing);
        final bar = find.byKey(const ValueKey('continue-bar-c9'));
        expect(tester.widget<Container>(bar).color, KiroTokens.primary);
        expect(tester.getSize(bar).width, 3);

        // Newest first by default.
        expect(tester.getTopLeft(find.text('Chapter 12')).dy,
            lessThan(tester.getTopLeft(find.text('Chapter 11')).dy));
        await tester.tap(find.byTooltip('Newest first'));
        await tester.pump();
        expect(find.byTooltip('Oldest first'), findsOneWidget);
        expect(tester.getTopLeft(find.text('Chapter 1')).dy,
            lessThan(tester.getTopLeft(find.text('Chapter 2')).dy));

        await tester.enterText(find.byType(TextField), '7');
        await tester.pump();
        expect(find.text('Chapter 7'), findsOneWidget);
        expect(find.text('Chapter 8'), findsNothing);

        // A row opens the reader at its chapter.
        await tester.tap(find.text('Chapter 7'));
        await tester.pumpAndSettle();
        expect(find.text('reader page'), findsOneWidget);
        expect((Get.arguments as Map)['chapterId'], 'c7');
      });

      testWidgets('$held: a long series pages in ranges of 100',
          (tester) async {
        await _pump(tester, _json(chapters: 250), size: size);
        await _toChapters(tester);
        KiroPill pill(String label) =>
            tester.widget<KiroPill>(find.widgetWithText(KiroPill, label));
        expect(pill('250–151').selected, isTrue);
        expect(find.text('Chapter 250'), findsOneWidget);
        // Only the rows near the screen are built, never the range's hundred.
        expect(
            find
                .byType(MangaChapterTile, skipOffstage: false)
                .evaluate()
                .length,
            lessThan(60));

        await tester.tap(find.widgetWithText(KiroPill, '150–51'));
        await tester.pump();
        expect(pill('150–51').selected, isTrue);
        expect(pill('250–151').selected, isFalse);
        expect(find.text('Chapter 150'), findsOneWidget);
        expect(find.text('Chapter 250'), findsNothing);
      });

      for (final scale in [1.3, 2.0]) {
        testWidgets('$held: text at $scale neither clips nor overflows',
            (tester) async {
          final errors = await _layoutErrors(() async {
            await _pump(
              tester,
              _json(
                  chapters: 12,
                  type: 'manhwa',
                  year: 2018,
                  description: List.filled(60, 'A long story.').join(' ')),
              size: size,
              textScale: scale,
              readlist: [_entry('frieren', score: 4)],
            );
            // Whatever the pane had to do to fit, its last control is
            // reachable.
            await tester.scrollUntilVisible(find.byType(ReadlistExtras), 80,
                scrollable: _startScrollable());
            await _toChapters(tester);
          });
          expect(errors, isEmpty);
          // The Read buttons span the pane, their labels inside them.
          for (final button in [
            find.byType(KiroPrimaryButton),
            find.byType(KiroSecondaryButton),
          ]) {
            final rect = tester.getRect(button);
            expect(rect.left, 24);
            expect(rect.right, _startWidth - 24);
            final label = tester.getRect(
                find.descendant(of: button, matching: find.byType(Text)));
            expect(label.top, greaterThanOrEqualTo(rect.top));
            expect(label.bottom, lessThanOrEqualTo(rect.bottom));
          }
        });
      }
    }

    testWidgets(
        'the cover is whole when there is room and gives way when '
        'there is not', (tester) async {
      await _pump(tester, _json(chapters: 12),
          size: _tabletUpright, readlist: [_entry('frieren', score: 4)]);
      final upright = tester.getRect(_cover);
      expect(upright.left, 24);
      expect(upright.width, _startWidth - 48);
      // 2:3, capped at 450.
      expect(upright.height, 450);
      expect(_position(tester, _startScrollable()).maxScrollExtent, 0);

      // Sideways the pane is 696 tall: the cover is cut short so that the
      // Read buttons and the rows under them stay on the screen.
      await _resize(tester, _tabletSideways);
      expect(tester.takeException(), isNull);
      final sideways = tester.getRect(_cover);
      expect(sideways.width, _startWidth - 48);
      expect(sideways.height, lessThan(450));
      expect(sideways.height, greaterThanOrEqualTo(160));
      expect(_position(tester, _startScrollable()).maxScrollExtent, 0);
      expect(tester.getRect(find.byType(ReadlistExtras)).bottom,
          lessThanOrEqualTo(_tabletSideways.height));
    });

    testWidgets('a short window: the start pane scrolls, nothing overflows',
        (tester) async {
      await _pump(tester, _json(chapters: 12),
          size: _tabletShort,
          textScale: 1.3,
          readlist: [_entry('frieren', score: 4)]);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsOneWidget);
      expect(tester.getRect(_cover).height, 160);
      final scroll = _position(tester, _startScrollable());
      expect(scroll.maxScrollExtent, greaterThan(0));
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(ReadlistExtras)).bottom,
          lessThanOrEqualTo(_tabletShort.height));
    });

    testWidgets(
        'with the keyboard up the start pane scrolls and the filter types',
        (tester) async {
      await _pump(tester, _json(chapters: 60),
          size: _tabletSideways, readlist: [_entry('frieren', score: 4)]);
      await _toChapters(tester);
      expect(_position(tester, _startScrollable()).maxScrollExtent, 0);

      // The keyboard takes 300 of the 776.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(TwoPane)).bottom,
          _tabletSideways.height - 300);
      final start = _position(tester, _startScrollable());
      expect(start.maxScrollExtent, greaterThan(0));
      await tester.enterText(find.byType(TextField), '57');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(MangaChapterTile), findsOneWidget);
      expect(find.text('Chapter 57'), findsOneWidget);
      // The pane's last control is still within reach.
      start.jumpTo(start.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(find.byType(ReadlistExtras)).bottom,
          lessThanOrEqualTo(_tabletSideways.height - 300));

      // Keyboard away: the pane fits again, the filter is as it was.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_position(tester, _startScrollable()).maxScrollExtent, 0);
      expect(find.text('Chapter 57'), findsOneWidget);
    });

    testWidgets('scrolling the chapters leaves the start pane where it was',
        (tester) async {
      await _pump(tester, _json(chapters: 60), size: _tabletSideways);
      final read =
          find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1');
      final before = tester.getRect(read);
      await tester.drag(_endScrollable(), const Offset(0, -400));
      await tester.pump();
      expect(_position(tester, _endScrollable()).pixels, greaterThan(0));
      expect(tester.getRect(read), before);
      expect(tester.getRect(_cover).top,
          tester.getRect(find.byType(KiroPageAppBar)).bottom + 8);
    });

    testWidgets(
        'the readlist, comments and the read buttons work from the '
        'start pane', (tester) async {
      final h = await _pump(tester, _json(), size: _tabletUpright);
      await tester.tap(find.byKey(const ValueKey('manga-readlist-button')));
      await tester.pumpAndSettle();
      expect(find.byType(KiroSheetHandle), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('readstatus-plan_to_read')));
      await tester.pumpAndSettle();
      expect(h.api.readlistCalls, ['status:frieren:plan_to_read']);
      // On the readlist now: the extras appear under the row, in the pane.
      expect(tester.getRect(find.byType(ReadlistExtras)).right,
          lessThanOrEqualTo(_startWidth - 24));
      await tester.tap(find.byKey(const ValueKey('manga-score-8')));
      await tester.pump();
      expect(find.text('8/10'), findsOneWidget);
      await _drainNotices(tester);

      await tester
          .tap(find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 3'));
      await tester.pumpAndSettle();
      expect(find.text('reader page'), findsOneWidget);
      expect(h.local.lastChapter('frieren'), 'c3');
    });

    testWidgets('turning the tablet keeps the filter, the sort and the place',
        (tester) async {
      await _pump(tester, _json(chapters: 250), size: _tabletUpright);
      await _toChapters(tester);
      await tester.tap(find.byTooltip('Newest first'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '2');
      await tester.pump();
      // Part of the way down the matches.
      _position(tester, _endScrollable()).jumpTo(150);
      await tester.pump();
      final list = tester.state(find.byType(MangaChapterSection));

      await _resize(tester, _tabletSideways);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsOneWidget);
      expect(tester.state(find.byType(MangaChapterSection)), same(list));
      expect(_position(tester, _endScrollable()).pixels, 150);
      expect(
          tester
              .widget<EditableText>(
                  find.byType(EditableText, skipOffstage: false))
              .controller
              .text,
          '2');
      expect(
          find.byTooltip('Oldest first', skipOffstage: false), findsOneWidget);

      // And a window made narrower than a tablet (split screen) is the
      // phone page around the same list.
      await _resize(tester, _phone);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsNothing);
      expect(find.byType(SliverAppBar), findsOneWidget);
      expect(
          tester.state(find.byType(MangaChapterSection, skipOffstage: false)),
          same(list));
      expect(
          tester
              .widget<EditableText>(
                  find.byType(EditableText, skipOffstage: false))
              .controller
              .text,
          '2');
      expect(_position(tester, _scrollable()).pixels, greaterThan(0));
    });

    testWidgets(
        'a tablet window too narrow for both halves keeps the one column, '
        'and turned sideways is two panes around the same list',
        (tester) async {
      // A small tablet held upright: beside a 360 start pane the chapter
      // list would be under 200 wide.
      const upright = Size(600, 960);
      const sideways = Size(960, 600);
      await _pump(tester, _json(chapters: 250),
          size: upright, readlist: [_entry('frieren', score: 4)]);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsNothing);
      expect(find.byType(KiroPageAppBar), findsNothing);
      expect(find.byType(SliverAppBar), findsOneWidget);
      // The page a tablet of this width had before, at the tablet gutter:
      // the cover beside the title and the two Read buttons side by side.
      expect(tester.getRect(_cover), const Rect.fromLTWH(24, 266, 110, 165));
      final read = tester.getRect(
          find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'));
      final latest = tester
          .getRect(find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 250'));
      expect(read.left, 24);
      expect(latest.top, read.top);
      expect(latest.right, upright.width - 24);
      // The score's stars at their full size: 25 x 34 each.
      expect(tester.getSize(find.byKey(const ValueKey('manga-score-1'))),
          const Size(25, 34));

      await _toChapters(tester);
      // The list and the rail under it share that gutter.
      expect(tester.getRect(_chapters).left, 24);
      expect(tester.getRect(_chapters).right, upright.width - 24);
      await tester.enterText(find.byType(TextField), '2');
      await tester.pump();
      _position(tester, _scrollable()).jumpTo(600);
      await tester.pump();
      final list =
          tester.state(find.byType(MangaChapterSection, skipOffstage: false));

      await _resize(tester, sideways);
      expect(tester.takeException(), isNull);
      expect(
          tester.widget<TwoPane>(find.byType(TwoPane)).startWidth, _startWidth);
      expect(find.byType(SliverAppBar), findsNothing);
      expect(
          tester.state(find.byType(MangaChapterSection, skipOffstage: false)),
          same(list));
      expect(_position(tester, _endScrollable()).pixels, 600);
      expect(
          tester
              .widget<EditableText>(
                  find.byType(EditableText, skipOffstage: false))
              .controller
              .text,
          '2');

      await _resize(tester, upright);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsNothing);
      expect(
          tester.state(find.byType(MangaChapterSection, skipOffstage: false)),
          same(list));
      expect(_position(tester, _scrollable()).pixels, 600);
    });

    testWidgets('a title with nothing to read keeps both panes',
        (tester) async {
      await _pump(tester, _json(reason: 'licensed_external'),
          size: _tabletUpright);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsOneWidget);
      expect(find.textContaining('Start reading'), findsNothing);
      final why =
          tester.getRect(find.byKey(const ValueKey('manga-no-chapters')));
      expect(why.left, _endLeft);
      expect(why.width, lessThanOrEqualTo(kColumnMaxWidth));
      expect(find.textContaining('officially licensed'), findsOneWidget);
    });

    testWidgets('a refused title is a centred column, not a line across',
        (tester) async {
      await _pump(tester, null,
          size: _tabletSideways,
          detailError:
              const MangaApiException(404, 'unavailable', unavailable: true));
      expect(tester.takeException(), isNull);
      final why =
          tester.getRect(find.byKey(const ValueKey('manga-no-chapters')));
      expect(why.width, lessThanOrEqualTo(kColumnMaxWidth));
      expect(why.center.dx, closeTo(_tabletSideways.width / 2, 0.5));
    });

    for (final size in [_tabletUpright, _tabletSideways, _tabletShort]) {
      testWidgets(
          '${size.width.toInt()} x ${size.height.toInt()}: while it loads, '
          'the placeholder is the two panes the page will have',
          (tester) async {
        final h = await _pump(tester, _json(), size: size);
        // Loading again, as before the first answer.
        h.c.detail.value = null;
        h.c.loading.value = true;
        await tester.pump();
        // Past the cross-fade: the page that was there has gone.
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.byType(MangaChapterSection), findsNothing);
        expect(tester.widget<TwoPane>(find.byType(TwoPane)).startWidth,
            _startWidth);
        final blocks = [
          for (final e in find.byType(Container).evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ];
        // Blocks in both panes, none across the hairline, and the rows of
        // the end pane no wider than the reading column they stand in for.
        expect(blocks.where((r) => r.right <= _startWidth - 24), isNotEmpty);
        final end = blocks.where((r) => r.left >= _endLeft).toList();
        expect(end, isNotEmpty);
        for (final r in blocks) {
          expect(r.right <= _startWidth - 24 || r.left >= _endLeft, isTrue,
              reason: '$r');
        }
        for (final r in end) {
          expect(r.width, lessThanOrEqualTo(kColumnMaxWidth));
        }
      });
    }

    testWidgets('on a phone the placeholder is the phone page it always was',
        (tester) async {
      final h = await _pump(tester, _json(), size: _phone);
      h.c.detail.value = null;
      h.c.loading.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsNothing);
      // The page's own geometry: the 250 hero, then the cover block at the
      // gutter, where the loaded page puts its cover; Back where the app bar
      // has it.
      final skeleton = find.byKey(const ValueKey('manga-detail-skeleton'));
      final blocks = [
        for (final e in find
            .descendant(of: skeleton, matching: find.byType(Container))
            .evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ];
      expect(blocks.first, const Rect.fromLTWH(16, 266, 110, 165));
      expect(find.byTooltip('Back'), findsOneWidget);
    });
  });

  group('a phone keeps its one column', () {
    testWidgets('upright: the banner, then cover beside title, in one list',
        (tester) async {
      await _pump(tester, _json(chapters: 12),
          size: _phone, readlist: [_entry('frieren', score: 4)]);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsNothing);
      expect(find.byType(KiroPageAppBar), findsNothing);
      expect(find.byType(SliverAppBar), findsOneWidget);
      expect(find.byType(CustomScrollView), findsOneWidget);
      // The 110 x 165 cover at the gutter, the title beside it.
      final cover = tester.getRect(_cover);
      expect(cover.left, 16);
      expect(cover.size, const Size(110, 165));
      final title = tester.getRect(find.byWidgetPredicate(
          (w) => w is Text && w.data == 'Frieren' && w.style?.fontSize == 24));
      expect(title.left, 16 + 110 + 14);
      expect(title.top, cover.top);
      // Full-width Read buttons, one over the other.
      final read = tester.getRect(
          find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'));
      expect(read.left, 16);
      expect(read.width, _phone.width - 32);
      expect(
          tester
              .getRect(
                  find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 12'))
              .top,
          read.bottom + 10);
      expect(
          tester.getRect(find.byType(ReadlistExtras)).width, _phone.width - 32);
      // The status in the middle of the column beside the cover, and the
      // genres side by side, each as wide as its label, centred.
      final status = tester.getRect(find.widgetWithText(KiroPill, 'Ongoing'));
      expect(status.left, title.left);
      expect(status.right, _phone.width - 16);
      await tester.scrollUntilVisible(
          find.widgetWithText(KiroPill, 'Adventure'), 100,
          scrollable: _scrollable());
      final fantasy = tester.getRect(find.widgetWithText(KiroPill, 'Fantasy'));
      final adventure =
          tester.getRect(find.widgetWithText(KiroPill, 'Adventure'));
      expect(fantasy.width, lessThan(_phone.width / 2));
      expect(adventure.top, fantasy.top);
      expect(adventure.left, closeTo(fantasy.right + 8, 0.01));
      // Centred: as much room on the left as on the right.
      expect(
          fantasy.left - 16, closeTo(_phone.width - 16 - adventure.right, 1));
    });

    testWidgets('turned sideways it is still a phone', (tester) async {
      await _pump(tester, _json(chapters: 12), size: _phoneSideways);
      expect(tester.takeException(), isNull);
      expect(find.byType(TwoPane), findsNothing);
      expect(find.byType(KiroPageAppBar), findsNothing);
      expect(find.byType(SliverAppBar), findsOneWidget);
      expect(tester.getRect(_cover).size, const Size(110, 165));
      // The wide-phone Read row, as before: the two buttons side by side.
      // It is under the fold of a window 384 tall.
      await tester.scrollUntilVisible(
          find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'), 100,
          scrollable: _scrollable());
      final read = tester.getRect(
          find.widgetWithText(KiroPrimaryButton, 'Start reading · Ch 1'));
      final latest = tester
          .getRect(find.widgetWithText(KiroSecondaryButton, 'Latest · Ch 12'));
      expect(read.left, 16);
      expect(latest.top, read.top);
      expect(latest.left, read.right + 10);
      expect(latest.right, _phoneSideways.width - 16);
    });
  });

  group('readlist', () {
    testWidgets('signed out, the readlist button goes to sign in',
        (tester) async {
      final h = await _pump(tester, _json(), signedIn: false);
      await tester.tap(find.byKey(const ValueKey('manga-readlist-button')));
      await tester.pumpAndSettle();
      expect(find.text('login page'), findsOneWidget);
      expect(h.api.readlistCalls, isEmpty);
    });

    testWidgets('signed out, the cached readlist is not shown', (tester) async {
      await _pump(tester, _json(), signedIn: false, local: {
        'manga_readlist_cache': [
          _entry('frieren', status: 'completed').toJson()
        ]
      });
      expect(find.text('Readlist'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
    });

    testWidgets('paints from the device mirror, then mirrors the server',
        (tester) async {
      final h = await _pump(tester, _json(), readlist: [
        _entry('frieren', status: 'dropped')
      ], local: {
        'manga_readlist_cache': [
          _entry('frieren', status: 'completed').toJson()
        ]
      });
      // The server's answer replaced the mirror's, and was written back.
      expect(find.text('Dropped'), findsOneWidget);
      expect(h.local.readlistCache.single.status, 'dropped');
    });

    testWidgets('adding a title saves it, mirrors it and subscribes alerts',
        (tester) async {
      final h = await _pump(tester, _json());
      await tester.tap(find.byKey(const ValueKey('manga-readlist-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('readstatus-plan_to_read')));
      await tester.pumpAndSettle();
      expect(h.api.readlistCalls, ['status:frieren:plan_to_read']);
      expect(find.text('Plan to read'), findsWidgets);
      expect(h.local.readlistCache.single.mangaId, 'frieren');
      expect(h.topics, ['+manga_frieren']);
      await _drainNotices(tester);
    });

    testWidgets('removing a title unsubscribes its alerts', (tester) async {
      final h = await _pump(tester, _json(),
          readlist: [_entry('frieren', status: 'reading')]);
      await tester.tap(find.byKey(const ValueKey('manga-readlist-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('readstatus-remove')));
      await tester.pumpAndSettle();
      expect(h.api.readlistCalls, ['remove:frieren']);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('manga-readlist-button')),
              matching: find.text('Readlist')),
          findsOneWidget);
      expect(h.topics, ['-manga_frieren']);
      await _drainNotices(tester);
    });

    testWidgets('score is optimistic and rolls back when refused',
        (tester) async {
      final h =
          await _pump(tester, _json(), readlist: [_entry('frieren', score: 4)]);
      expect(find.text('4/10'), findsOneWidget);
      h.api.readlistWriteOk = false;
      await tester.tap(find.byKey(const ValueKey('manga-score-8')));
      await tester.pump();
      expect(h.api.readlistCalls, ['score:frieren:8']);
      expect(find.text('4/10'), findsOneWidget); // rolled back
      h.api.readlistWriteOk = true;
      await tester.tap(find.byKey(const ValueKey('manga-score-8')));
      await tester.pump();
      expect(find.text('8/10'), findsOneWidget);
      await _drainNotices(tester);
    });

    testWidgets('the alert toggle flips the device topic with the server',
        (tester) async {
      final h = await _pump(tester, _json(),
          setUp: (api) => api.readlistEntries = [_entry('frieren')]);
      expect(find.byTooltip('New-chapter alerts on'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('manga-notify-toggle')));
      await tester.pump();
      expect(h.api.readlistCalls, ['notify:frieren:false']);
      expect(h.topics, ['-manga_frieren']);
      expect(find.byTooltip('Notify me about new chapters'), findsOneWidget);
      await _drainNotices(tester);
    });

    testWidgets('a refused alert toggle rolls back and leaves the topic',
        (tester) async {
      final h = await _pump(tester, _json(),
          readlist: [_entry('frieren', notify: false)]);
      h.api.readlistWriteOk = false;
      await tester.tap(find.byKey(const ValueKey('manga-notify-toggle')));
      await tester.pump();
      expect(h.topics, isEmpty);
      expect(find.byTooltip('Notify me about new chapters'), findsOneWidget);
      await _drainNotices(tester);
    });
  });

  group('resolveResume', () {
    final chapters = [
      for (var n = 1; n <= 3; n++)
        MangaChapter('c$n', 'Chapter $n', number: n.toDouble()),
    ];

    test('server position wins over the local hint', () {
      final r = resolveResume(
        chapters: chapters,
        reads: const MangaReads(
            last: MangaReadPosition(chapterId: 'c2', page: 4, totalPages: 20)),
        localLastChapterId: 'c1',
      );
      expect(r?.chapter.id, 'c2');
      expect(r?.pageIndex, 4);
    });

    test('a finished chapter resumes at the next one', () {
      final r = resolveResume(
        chapters: chapters,
        reads: const MangaReads(
            last: MangaReadPosition(chapterId: 'c2', page: 19, totalPages: 20)),
      );
      expect(r?.chapter.id, 'c3');
      expect(r?.pageIndex, 0);
    });

    test('unknown chapter → no resume', () {
      expect(
          resolveResume(chapters: chapters, localLastChapterId: 'zz'), isNull);
    });
  });

  test('route argument: a bare slug, or a map carrying one', () {
    expect(mangaDetailSlugFrom('solo-leveling'), 'solo-leveling');
    expect(mangaDetailSlugFrom({'slug': 'solo-leveling'}), 'solo-leveling');
    expect(mangaDetailSlugFrom(null), '');
  });

  test('alert topic matches the server: manga_ + slug with - → _', () {
    expect(mangaTopicForSlug('solo-leveling'), 'manga_solo_leveling');
    expect(mangaTopicForSlug('one-piece-2'), 'manga_one_piece_2');
  });

  group('mangaSlugFromPush', () {
    test('a manga comment reply/like opens its slug', () {
      expect(
          mangaSlugFromPush({
            'type': 'comment_reply',
            'targetType': 'manga',
            'targetId': 'solo-leveling',
            'detailUrl': 'solo-leveling',
          }),
          'solo-leveling');
      expect(
          mangaSlugFromPush({
            'type': 'comment_like',
            'targetType': 'manga',
            'detailUrl': 'solo-leveling',
          }),
          'solo-leveling');
    });

    test('a new-chapter alert opens its slug', () {
      expect(
          mangaSlugFromPush({
            'type': 'manga_chapter',
            'slug': 'solo-leveling',
            'chapterId': 'solo-leveling/chapter-201',
            'title': 'Solo Leveling',
          }),
          'solo-leveling');
    });

    test('anime pushes are left to the anime routing', () {
      expect(
          mangaSlugFromPush({
            'type': 'comment_reply',
            'targetType': 'anime',
            'targetId': '/series/one-piece/',
            'detailUrl': '/series/one-piece/',
          }),
          isNull);
      expect(
          mangaSlugFromPush(
              {'title': 'One Piece', 'detailUrl': '/series/one-piece/'}),
          isNull);
      expect(
          mangaSlugFromPush({'targetType': 'manga', 'targetId': ' '}), isNull);
    });
  });
}
