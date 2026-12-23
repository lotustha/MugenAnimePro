import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_sections.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_view.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_sheet.dart';

import 'fake_manga_api.dart';

/// Holds `home()` until [gate] opens (the loading state).
class _HeldApi extends FakeMangaApi {
  final gate = Completer<void>();

  @override
  Future<MangaHomeData> home() async {
    await gate.future;
    return super.home();
  }

  @override
  Future<MangaPage<MangaCard>> popularPage({int page = 1}) async {
    await gate.future;
    return super.popularPage(page: page);
  }
}

MangaCard mcard(String slug,
        {String? type, String? latest, String status = 'Ongoing'}) =>
    MangaCard(
      id: slug,
      slug: slug,
      title: 'Title $slug',
      thumbnail: '',
      status: status,
      type: type,
      latestChapter: latest == null
          ? null
          : MangaLatestChapter(id: '$slug-c', number: latest),
    );

MangaDetail detailOf(List<String> genres, {String description = ''}) =>
    MangaDetail.fromJson({
      'title': 'T',
      'description': description,
      'genres': [
        for (final g in genres) {'name': g}
      ],
    });

final _routes = [
  GetPage(
      name: Routes.MANGA_BROWSE,
      page: () => Scaffold(body: Text('browse ${Get.arguments}'))),
  GetPage(
      name: Routes.MANGA_DETAIL,
      page: () => Scaffold(body: Text('detail ${Get.arguments}'))),
  GetPage(name: Routes.LOGIN, page: () => const Scaffold(body: Text('login'))),
  GetPage(
      name: Routes.MANGA_HISTORY,
      page: () => const Scaffold(body: Text('history'))),
];

var _boxes = 0;
late GetStorage _box;

Future<FakeMangaApi> _pump(
  WidgetTester tester, {
  FakeMangaApi? api,
  List<MangaContinueEntry>? continueEntries,
  MangaStreak? streak,
  MangaHomeData home = const MangaHomeData(),
  List<MangaCard> popular = const [],
  bool popularHasNext = false,
  List<String> genres = const [],
  Map<int, List<MangaCard>> morePages = const {},
  List<MangaContinueEntry> history = const [],
  MangaDetail Function(String slug)? detailFor,
  Map<String, List<MangaCard>> searchByGenres = const {},
  bool homeFails = false,
  bool popularFails = false,
  bool signedIn = true,
  // Tall enough that every section is built without scrolling.
  Size size = const Size(390, 3000),
  double pixelRatio = 1,
  double textScale = 1,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = pixelRatio;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final fake = (api ?? FakeMangaApi())
    ..continueEntries = continueEntries
    ..streakData = streak
    ..homeData = home
    ..popular = popular
    ..popularHasNext = popularHasNext
    ..genreList = genres
    ..morePages = morePages
    ..historyEntries = history
    ..detailFor = detailFor
    ..searchByGenres = searchByGenres
    ..homeFails = homeFails
    ..popularFails = popularFails;
  Get.put<MangaApi>(fake);
  Get.put(MangaHomeController(
      box: _box, setTopic: (_, __) async {}, signedIn: () => signedIn));
  await tester.pumpWidget(
      GetMaterialApp(getPages: _routes, home: const MangaHomeView()));
  if (settle) {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  return fake;
}

Finder _homeScrollable() => find
    .descendant(
        of: find.byKey(const ValueKey('manga-home')),
        matching: find.byType(Scrollable))
    .first;

const _reading = MangaContinueEntry(
  slug: 'reading-this',
  title: 'Reading This',
  thumbnail: '',
  chapterId: 'reading-this/chapter-12',
  chapterNumber: '12',
  page: 4,
  totalPages: 20,
);

/// Everything the home can show at once.
Future<FakeMangaApi> _pumpFull(WidgetTester tester,
        {Size size = const Size(390, 3000),
        double pixelRatio = 1,
        double textScale = 1}) =>
    _pump(
      tester,
      size: size,
      pixelRatio: pixelRatio,
      textScale: textScale,
      continueEntries: const [_reading],
      streak: const MangaStreak(current: 5, best: 8, todayDone: true),
      home: MangaHomeData(
        trending: [
          mcard('t1', type: 'manhwa', latest: '40'),
          for (var i = 2; i <= 6; i++) mcard('t$i', type: 'manga'),
        ],
        recent: [for (var i = 0; i < 5; i++) mcard('r$i', latest: '3$i')],
      ),
      genres: const ['Romance', 'Comedy', 'Action', 'Drama'],
      popular: [for (var i = 0; i < 12; i++) mcard('p$i')],
      detailFor: (s) => detailOf(['Action', 'Fantasy', 'Martial Arts', 'Drama'],
          description: 'An exiled   swordmaster awakens.'),
      searchByGenres: {
        '': [for (var i = 0; i < 12; i++) mcard('s$i')],
      },
    );

void main() {
  setUpAll(() {
    final dir = Directory.systemTemp.createTempSync('gs_manga_home').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() async {
    // A box of its own per test: the home payload one test caches must not
    // paint as the next one's.
    final name = 'manga_home_view_${_boxes++}';
    await GetStorage.init(name);
    _box = GetStorage(name);
    Get.reset();
    featuredMayAdvanceOverride = () => false;
  });
  tearDown(() {
    Get.reset();
    featuredMayAdvanceOverride = null;
  });

  group('layout', () {
    testWidgets(
        'chips, Continue reading, the hero, Latest updates, '
        'Trending, then Popular, in that order', (tester) async {
      await _pumpFull(tester);
      expect(tester.takeException(), isNull);
      double top(Finder f) => tester.getTopLeft(f.first).dy;
      final order = [
        find.text('All'),
        find.text('Continue reading'),
        find.byType(MangaHeroCard),
        find.text('Latest updates'),
        find.text('Trending'),
      ];
      for (var i = 1; i < order.length; i++) {
        expect(top(order[i]), greaterThan(top(order[i - 1])), reason: '$i');
      }
      await tester.scrollUntilVisible(find.text('Popular'), 300,
          scrollable: _homeScrollable());
      await tester.scrollUntilVisible(find.text('Title p0'), 300,
          scrollable: _homeScrollable());
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'the Mugen Pro header: mark, History and Search as 36 dp faces '
        'in 44 dp targets', (tester) async {
      await _pump(tester, popular: [mcard('p0')]);
      expect(find.byType(KiroHeaderBar), findsOneWidget);
      expect(find.byType(KiroLogo), findsOneWidget);
      expect(find.text('Mugen Pro'), findsOneWidget);
      expect(tester.getSize(find.byType(KiroHeaderBar)).height,
          KiroHomeHeader.height);
      for (final tip in ['History', 'Search manga and manhwa']) {
        final button = find.ancestor(
            of: find.byTooltip(tip), matching: find.byType(KiroIconButton));
        expect(tester.getSize(button), const Size(44, 44), reason: tip);
      }
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(find.text('history'), findsOneWidget);
    });

    testWidgets('signed out / unsupported hides continue + streak',
        (tester) async {
      await _pump(
        tester,
        home: MangaHomeData(trending: [mcard('t1')]),
        popular: [mcard('p0')],
      );
      expect(find.text('Continue reading'), findsNothing);
      expect(find.byKey(const ValueKey('manga-streak-chip')), findsNothing);
      expect(find.text('Trending'), findsOneWidget);
      // No genres → no chips row.
      expect(find.byKey(const ValueKey('manga-genre-row')), findsNothing);
      // No recent → no Latest updates.
      expect(find.text('Latest updates'), findsNothing);
    });
  });

  group('chips', () {
    testWidgets(
        'All is selected; Action and Comedy are the quick genres; '
        'a genre opens the browse page', (tester) async {
      await _pumpFull(tester);
      final all = tester.widget<KiroChip>(find.widgetWithText(KiroChip, 'All'));
      expect(all.selected, isTrue);
      final row = find.byKey(const ValueKey('manga-genre-row'));
      final labels = [
        for (final c in tester.widgetList<KiroChip>(
            find.descendant(of: row, matching: find.byType(KiroChip))))
          c.label
      ];
      expect(labels, ['All', 'Action', 'Comedy', 'Genres']);
      expect(
          tester
              .widget<KiroChip>(find.widgetWithText(KiroChip, 'Genres'))
              .trailing,
          Icons.expand_more);
      await tester.tap(find.widgetWithText(KiroChip, 'Comedy'));
      await tester.pumpAndSettle();
      expect(find.text('browse {genre: Comedy}'), findsOneWidget);
    });

    testWidgets('Genres lists every genre in a sheet', (tester) async {
      await _pumpFull(tester);
      await tester.tap(find.widgetWithText(KiroChip, 'Genres'));
      await tester.pumpAndSettle();
      expect(find.byType(AppSheetHandle), findsOneWidget);
      final picker = find.byKey(const ValueKey('manga-genre-picker'));
      for (final g in ['Romance', 'Comedy', 'Action', 'Drama']) {
        expect(find.descendant(of: picker, matching: find.text(g)),
            findsOneWidget);
      }
      await tester
          .tap(find.descendant(of: picker, matching: find.text('Drama')));
      await tester.pumpAndSettle();
      expect(find.text('browse {genre: Drama}'), findsOneWidget);
    });

    test('quick genres fall back to the first ones', () {
      expect(mangaQuickGenres(const ['Drama', 'Horror', 'Isekai']),
          ['Drama', 'Horror']);
      expect(mangaQuickGenres(const ['comedy', 'Drama']), ['comedy', 'Drama']);
      expect(mangaQuickGenres(const []), isEmpty);
    });
  });

  group('Continue reading', () {
    testWidgets(
        'the Continue watching card: 256 wide, CH badge, page line, '
        'progress, the streak beside the heading', (tester) async {
      await _pumpFull(tester);
      final card = find.byType(KiroResumeCard).first;
      expect(tester.getSize(card).width, kResumeCardWidth);
      expect(find.text('CH 12'), findsOneWidget);
      expect(find.text('Page 5 of 20'), findsOneWidget);
      expect(find.byKey(const ValueKey('resume-progress')), findsOneWidget);
      expect(find.text('🔥 5-day streak'), findsOneWidget);
      final heading = tester.getRect(find.ancestor(
          of: find.text('Continue reading'),
          matching: find.byType(KiroSectionHeading)));
      final chip =
          tester.getRect(find.byKey(const ValueKey('manga-streak-chip')));
      expect(chip.right, lessThanOrEqualTo(heading.right));
      expect(chip.top, greaterThanOrEqualTo(heading.top));
    });

    testWidgets('long-press opens an AppSheet whose Remove forgets the title',
        (tester) async {
      final api = await _pump(tester,
          continueEntries: const [_reading], popular: [mcard('p0')]);
      await tester.longPress(find.text('Reading This'));
      await tester.pumpAndSettle();
      expect(find.byType(AppSheetHandle), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('continue-remove')));
      await tester.pumpAndSettle();
      expect(api.deleted, ['reading-this']);
    });

    test('resume lines', () {
      expect(mangaResumeSubtitle(_reading), 'Page 5 of 20');
      expect(mangaResumeBadge(_reading), 'CH 12');
      expect(mangaResumeBadge(entry('x')), 'CH 1');
      const bare = MangaContinueEntry(
          slug: 's', title: 's', thumbnail: '', chapterId: 'c');
      expect(mangaResumeSubtitle(bare), 'Resume');
      expect(mangaResumeBadge(bare), isNull);
    });
  });

  group('spotlight hero', () {
    testWidgets(
        'the cover card: chapter tag, type, genres, title, two-line '
        'synopsis, Read Now and My List', (tester) async {
      await _pumpFull(tester);
      final hero = find.byType(MangaHeroCard);
      expect(hero, findsOneWidget);
      Finder inHero(Finder f) => find.descendant(of: hero, matching: f);
      expect(inHero(find.text('NEW CHAPTER · CH 40')), findsOneWidget);
      expect(inHero(find.text('Manhwa')), findsOneWidget);
      expect(
          inHero(find.text('Action · Fantasy · Martial Arts')), findsOneWidget);
      final title = tester.widget<Text>(inHero(find.text('Title t1')));
      expect(title.style, KiroText.displayLgMobile);
      expect(title.maxLines, 2);
      final synopsis = tester
          .widget<Text>(inHero(find.text('An exiled swordmaster awakens.')));
      expect(synopsis.maxLines, 2);
      expect(inHero(find.text('Read Now')), findsOneWidget);
      expect(inHero(find.text('My List')), findsOneWidget);
      // 4:5 on a phone, the buttons each half the width, 44 dp targets.
      final rect = tester.getRect(hero);
      expect(rect.height, closeTo(rect.width * 5 / 4, 0.5));
      final read =
          tester.getSize(find.byKey(const ValueKey('manga-hero-read')));
      final list =
          tester.getSize(find.byKey(const ValueKey('manga-hero-list')));
      expect(read.width, list.width);
      expect(read.height, greaterThanOrEqualTo(44));
    });

    testWidgets(
        'a title with no chapter number, type or detail shows none '
        'of them', (tester) async {
      await _pump(tester,
          home: MangaHomeData(trending: [mcard('bare')]),
          popular: [mcard('p0')]);
      final hero = find.byType(MangaHeroCard);
      expect(find.byKey(const ValueKey('manga-hero-tag')), findsNothing);
      expect(find.descendant(of: hero, matching: find.byType(KiroTag)),
          findsNothing);
      expect(find.descendant(of: hero, matching: find.text('Title bare')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'My List adds to the readlist and reads In My List; again '
        'takes it off', (tester) async {
      final api = await _pumpFull(tester);
      await tester.tap(find.byKey(const ValueKey('manga-hero-list')));
      await tester.pump();
      await tester.pump();
      expect(api.readlistCalls, ['status:t1:plan_to_read']);
      expect(find.text('In My List'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('manga-hero-list')));
      await tester.pump();
      await tester.pump();
      expect(api.readlistCalls.last, 'remove:t1');
      expect(find.text('My List'), findsOneWidget);
    });

    testWidgets('signed out, My List goes to sign in', (tester) async {
      final api = await _pump(tester,
          signedIn: false,
          home: MangaHomeData(trending: [mcard('t1')]),
          popular: [mcard('p0')]);
      await tester.tap(find.byKey(const ValueKey('manga-hero-list')));
      await tester.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);
      expect(api.readlistCalls, isEmpty);
    });

    testWidgets('a title in progress reads Continue', (tester) async {
      await _pump(tester,
          continueEntries: [entry('t1', title: 'Title t1')],
          home: MangaHomeData(trending: [mcard('t1')]),
          popular: [mcard('p0')]);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('manga-hero-read')),
              matching: find.text('Continue')),
          findsOneWidget);
    });

    testWidgets('dots: one per slide, five at most', (tester) async {
      await _pumpFull(tester);
      expect(find.byKey(const ValueKey('featured-dots')), findsOneWidget);
      expect(find.byKey(const ValueKey('featured-dot-4')), findsOneWidget);
      expect(find.byKey(const ValueKey('featured-dot-5')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('featured-dot-2')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
          find.descendant(
              of: find.byType(MangaHeroCard), matching: find.text('Title t3')),
          findsOneWidget);
    });
  });

  testWidgets(
      'hero slides: the cover crossfades over a steady frame, the '
      'buttons hold', (tester) async {
    await _pumpFull(tester);
    final before = tester.getSize(find.byType(MangaHeroCard));
    await tester.tap(find.byKey(const ValueKey('featured-dot-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final cards = find.byType(MangaHeroCard);
    expect(cards, findsNWidgets(2));
    double buttons(Finder card) => tester
        .widget<Opacity>(find
            .ancestor(
                of: find.descendant(
                    of: card,
                    matching: find.byKey(const ValueKey('manga-hero-list'))),
                matching: find.byType(Opacity))
            .first)
        .opacity;
    expect(buttons(cards.last), 1);
    expect(buttons(cards.first), 0);
    expect(tester.getSize(cards.last), before);
    await tester.pump(kSpotlightSlideDuration);
    await tester.pump();
    expect(find.byType(MangaHeroCard), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(MangaHeroCard), matching: find.text('Title t2')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hero slides under reduced motion change at once',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpFull(tester);
    await tester.tap(find.byKey(const ValueKey('featured-dot-1')));
    await tester.pump();
    await tester.pump();
    expect(find.byType(MangaHeroCard), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(MangaHeroCard), matching: find.text('Title t2')),
        findsOneWidget);
  });

  group('Latest updates', () {
    testWidgets(
        '176 dp cards with the chapter on the art and the title; '
        'See all lists them all', (tester) async {
      await _pumpFull(tester);
      final card = find.byType(MangaUpdateCard).first;
      expect(tester.getSize(card).width, kMangaUpdateCardWidth);
      expect(find.descendant(of: card, matching: find.text('Ch 30')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Title r0')),
          findsOneWidget);
      expect(find.textContaining('Updated'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('seeAll:Latest updates')));
      await tester.pumpAndSettle();
      expect(find.byType(MangaShelfPage), findsOneWidget);
      expect(find.text('Title r4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Trending', () {
    testWidgets(
        'three 3:4 posters with the type, the title and the first '
        'genre; See all lists the whole feed', (tester) async {
      await _pumpFull(tester);
      final tiles = find.byType(MangaTrendingTile);
      expect(tiles, findsNWidgets(3));
      expect(find.descendant(of: tiles.first, matching: find.text('MANHWA')),
          findsOneWidget);
      expect(find.descendant(of: tiles.at(1), matching: find.text('MANGA')),
          findsOneWidget);
      expect(find.descendant(of: tiles.first, matching: find.text('Action')),
          findsOneWidget);
      final poster = tester.getSize(find
          .descendant(of: tiles.first, matching: find.byType(AspectRatio))
          .first);
      expect(poster.width / poster.height, closeTo(3 / 4, 0.01));
      await tester.tap(find.byKey(const ValueKey('seeAll:Trending')));
      await tester.pumpAndSettle();
      expect(find.byType(MangaShelfPage), findsOneWidget);
      expect(find.text('Title t6'), findsOneWidget);
    });

    testWidgets('without a detail the status stands in for the genre',
        (tester) async {
      await _pump(tester,
          home: MangaHomeData(trending: [mcard('t1', status: 'Completed')]),
          popular: [mcard('p0')]);
      expect(
          find.descendant(
              of: find.byType(MangaTrendingTile),
              matching: find.text('Completed')),
          findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('loading: skeletons for the hero, the shelves and Popular',
        (tester) async {
      final api = _HeldApi();
      await _pump(tester, api: api, settle: false);
      await tester.pump();
      expect(find.byKey(const ValueKey('manga-hero-skeleton')), findsOneWidget);
      expect(find.byKey(const ValueKey('manga-latest-skeleton')), findsWidgets);
      expect(
          find.byKey(const ValueKey('manga-trending-skeleton')), findsWidgets);
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-popular-skeleton')), 300,
          scrollable: _homeScrollable());
      expect(tester.takeException(), isNull);
      api.gate.complete();
      await tester.pump();
      await tester.pump();
    });

    testWidgets('both feeds down: one error card, Retry reloads them',
        (tester) async {
      final api = await _pump(tester, homeFails: true, popularFails: true);
      final error = find.byKey(const ValueKey('manga-home-error'));
      expect(error, findsOneWidget);
      expect(find.text('Couldn’t load manga'), findsOneWidget);
      expect(find.text('Popular'), findsNothing);
      api
        ..homeFails = false
        ..popularFails = false
        ..homeData = MangaHomeData(trending: [mcard('t1')])
        ..popular = [mcard('p0')];
      await tester
          .tap(find.descendant(of: error, matching: find.text('Retry')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(error, findsNothing);
      expect(find.byType(MangaHeroCard), findsOneWidget);
    });

    testWidgets('popular down alone: its own error card with Retry',
        (tester) async {
      final api = await _pump(tester,
          popularFails: true, home: MangaHomeData(trending: [mcard('t1')]));
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('manga-popular-error')), 300,
          scrollable: _homeScrollable());
      api
        ..popularFails = false
        ..popular = [mcard('p0')];
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('manga-popular-error')),
          matching: find.text('Retry')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Title p0'), findsOneWidget);
    });

    testWidgets('an empty catalogue says so', (tester) async {
      await _pump(tester);
      expect(find.text('Nothing here yet'), findsOneWidget);
    });

    testWidgets('pull to refresh reloads the feeds', (tester) async {
      // A phone: the pull to arm is a quarter of the viewport.
      final api = await _pump(tester,
          size: const Size(390, 844),
          home: MangaHomeData(trending: [mcard('t1')]),
          popular: [mcard('p0')]);
      expect(api.popularCalls, [1]);
      await tester.fling(_homeScrollable(), const Offset(0, 800), 1000);
      await tester.pumpAndSettle();
      expect(api.popularCalls, [1, 1]);
    });
  });

  testWidgets('popular grid loads more pages and stops at an empty one', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      popular: [for (var i = 0; i < 12; i++) mcard('a$i')],
      popularHasNext: true,
      morePages: {
        2: [for (var i = 0; i < 12; i++) mcard('b$i')],
      },
    );
    final scrollable = _homeScrollable();
    await tester.scrollUntilVisible(find.text('Title b11'), 400,
        scrollable: scrollable, maxScrolls: 80);
    expect(api.popularCalls, contains(2));
    for (var i = 0; i < 10; i++) {
      await tester.drag(scrollable, const Offset(0, -800));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(api.popularCalls, [1, 2, 3]);
  });

  group('search', () {
    testWidgets('shows a filter button with the action colours',
        (tester) async {
      await _pump(tester, popular: [mcard('p0')]);
      await tester.tap(find.byTooltip('Search manga and manhwa'));
      await tester.pump();
      expect(find.byTooltip('Filters'), findsOneWidget);
      expect(find.byTooltip('Close search'), findsOneWidget);
      expect(tester.widget<Badge>(find.byType(Badge)).backgroundColor,
          AppColors.action);
      // Empty query, no filters → still the home, never a 400-bound search.
      expect(find.byKey(const ValueKey('manga-home')), findsOneWidget);
      await tester.tap(find.byTooltip('Close search'));
      await tester.pump();
      expect(find.byTooltip('Filters'), findsNothing);
    });

    testWidgets(
        'filter sheet: the picked chip and Apply are the off-white '
        'action', (tester) async {
      await _pump(tester, popular: [mcard('p0')]);
      await tester.tap(find.byTooltip('Search manga and manhwa'));
      await tester.pump();
      await tester.tap(find.byTooltip('Filters'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final picked = tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Any').first);
      expect(picked.selected, isTrue);
      expect(picked.selectedColor, AppColors.action);
      final apply = tester
          .widget<FilledButton>(
              find.byKey(const ValueKey('manga-filter-apply')))
          .style!;
      expect(apply.backgroundColor!.resolve({}), AppColors.action);
    });

    testWidgets(
        'typing a query shows its results after the debounce, in '
        'the redesign\'s tiles', (tester) async {
      final api = await _pump(tester, popular: [
        mcard('p0')
      ], searchByGenres: {
        '': [mcard('s0', type: 'manhua')]
      });
      await tester.tap(find.byTooltip('Search manga and manhwa'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'solo');
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.searchCalls, isEmpty); // still debouncing
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(api.searchCalls, ['solo']);
      expect(find.byKey(const ValueKey('manga-home')), findsNothing);
      expect(
          find.descendant(
              of: find.byType(MangaCardTile),
              matching: find.byType(KiroPosterFrame)),
          findsOneWidget);
      expect(find.text('MANHUA'), findsOneWidget);
    });
  });

  testWidgets('recommendation rows exclude read titles and each other', (
    tester,
  ) async {
    await _pump(
      tester,
      home: MangaHomeData(trending: [mcard('t1')]),
      popular: [mcard('p0')],
      continueEntries: [entry('seed', title: 'Frieren')],
      history: [entry('read1', title: 'Already Read')],
      detailFor: (s) => switch (s) {
        'seed' => detailWith(['Fantasy', 'Adventure'], canonical: 'mp-seed'),
        _ => detailWith(['Fantasy']),
      },
      searchByGenres: {
        'Adventure,Fantasy': [
          mcard('seed'),
          mcard('mp-seed'),
          mcard('read1'),
          mcard('b1'),
          mcard('b2'),
          mcard('b3'),
        ],
        'Fantasy': [mcard('b1'), mcard('m1'), mcard('m2'), mcard('m3')],
      },
    );
    final scrollable = _homeScrollable();
    await tester.scrollUntilVisible(find.text('Because you read Frieren'), 200,
        scrollable: scrollable);
    expect(find.text('Title b1'), findsOneWidget); // once: not in "More in"
    expect(find.text('Title seed'), findsNothing);
    expect(find.text('Title mp-seed'), findsNothing);
    expect(find.text('Title read1'), findsNothing);
    await tester.scrollUntilVisible(find.text('More in Fantasy'), 200,
        scrollable: scrollable);
    expect(find.text('Title m1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('seeAll:More in Fantasy')));
    await tester.pumpAndSettle();
    expect(find.text('browse {genre: Fantasy}'), findsOneWidget);
  });

  testWidgets('recommendation rows hide without enough data', (tester) async {
    await _pump(
      tester,
      home: MangaHomeData(trending: [mcard('t1')]),
      popular: [mcard('p0')],
      continueEntries: [entry('seed', title: 'Frieren')],
      detailFor: (_) => detailWith(['Fantasy']),
      searchByGenres: {
        'Fantasy': [mcard('a'), mcard('b')],
      },
    );
    expect(find.byKey(const ValueKey('manga-recommend')), findsNothing);
  });

  group('by size', () {
    /// Scrolls the whole home top to bottom, failing on any overflow.
    Future<void> scrollThrough(WidgetTester tester) async {
      final scrollable = _homeScrollable();
      for (var i = 0; i < 30; i++) {
        await tester.drag(scrollable, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull, reason: 'scroll $i');
      }
    }

    for (final (name, size) in const [
      ('a 360x800 phone', Size(360, 800)),
      ('a landscape phone', Size(800, 360)),
      ('a tablet', Size(800, 1280)),
      ('a landscape tablet', Size(1280, 800)),
    ]) {
      testWidgets('$name: nothing overflows', (tester) async {
        await _pumpFull(tester, size: size, pixelRatio: 1);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester);
      });
    }

    testWidgets('a 360x800 phone at 1.3x text: nothing overflows',
        (tester) async {
      await _pumpFull(tester,
          size: const Size(360, 800), pixelRatio: 1, textScale: 1.3);
      expect(tester.takeException(), isNull);
      await scrollThrough(tester);
    });

    testWidgets('a landscape phone: the hero keeps to the window height',
        (tester) async {
      await _pumpFull(tester, size: const Size(800, 360), pixelRatio: 1);
      await tester.scrollUntilVisible(find.byType(MangaHeroCard), 200,
          scrollable: _homeScrollable());
      expect(tester.getSize(find.byType(MangaHeroCard)).height, 320);
    });

    for (final (size, gutter) in const [
      (Size(390, 844), 16.0),
      (Size(776, 1242), 24.0),
      (Size(1164, 776), 24.0),
    ]) {
      testWidgets(
          '$size: sections, grid and search start at the $gutter '
          'gutter', (tester) async {
        await _pumpFull(tester, size: size, pixelRatio: 1);
        expect(tester.getTopLeft(find.text('Continue reading')).dx, gutter);
        expect(tester.getRect(find.byType(KiroResumeCard).first).left, gutter);
        Future<void> reach(Finder f) => tester.scrollUntilVisible(f, 200,
            scrollable: _homeScrollable());
        await reach(find.byType(MangaHeroCard));
        expect(tester.getRect(find.byType(MangaHeroCard)).left, gutter);
        await reach(find.byKey(const ValueKey('manga-latest')));
        expect(tester.getRect(find.byType(MangaUpdateCard).first).left, gutter);
        await reach(find.byKey(const ValueKey('manga-trending')));
        expect(
            tester.getRect(find.byType(MangaTrendingTile).first).left, gutter);
        await tester.scrollUntilVisible(find.text('Title p0'), 300,
            scrollable: _homeScrollable());
        final tile = find.ancestor(
            of: find.text('Title p0'), matching: find.byType(MangaCardTile));
        expect(tester.getRect(tile).left, gutter);
        // A wider window gains columns, not bigger tiles.
        expect(tester.getSize(tile).width, lessThan(170 + 12));
        // Each row is exactly the poster and its caption.
        final art = tester.getSize(find
            .descendant(of: tile, matching: find.byType(AspectRatio))
            .first);
        expect(art.width / art.height, closeTo(3 / 4, 0.01));

        await tester.tap(find.byTooltip('Search manga and manhwa'));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'solo');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        await tester.pump();
        expect(
            tester
                .getRect(find.ancestor(
                    of: find.text('Title s0'),
                    matching: find.byType(MangaCardTile)))
                .left,
            gutter);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
        'outside the redesign the skeletons keep their look and '
        'gutter', (tester) async {
      tester.view.physicalSize = const Size(776, 1242);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
          theme: darkTheme, home: const Scaffold(body: MangaGridSkeleton())));
      final grid = tester.widget<GridView>(find.byType(GridView));
      expect(grid.padding, const EdgeInsets.fromLTRB(24, 16, 24, 16));
      expect(
          grid.gridDelegate, isA<SliverGridDelegateWithMaxCrossAxisExtent>());
      await tester.pumpWidget(GetMaterialApp(
          theme: darkTheme, home: const Scaffold(body: MangaRailSkeleton())));
      final rail = find.descendant(
          of: find.byType(MangaRailSkeleton), matching: find.byType(ListView));
      expect(tester.getRect(rail).left, 24);
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('the poster grid delegate fits whole tiles to the width', () {
    const d = KiroPosterGridDelegate(maxTile: 140, captionHeight: 44);
    final layout = d.getLayout(const SliverConstraints(
      axisDirection: AxisDirection.down,
      growthDirection: GrowthDirection.forward,
      userScrollDirection: ScrollDirection.idle,
      scrollOffset: 0,
      precedingScrollExtent: 0,
      overlap: 0,
      remainingPaintExtent: 800,
      crossAxisExtent: 328,
      crossAxisDirection: AxisDirection.right,
      viewportMainAxisExtent: 800,
      remainingCacheExtent: 1000,
      cacheOrigin: 0,
    )) as SliverGridRegularTileLayout;
    expect(layout.crossAxisCount, 3);
    expect(layout.childCrossAxisExtent, closeTo((328 - 24) / 3, 0.001));
    expect(layout.childMainAxisExtent,
        closeTo((328 - 24) / 3 * 4 / 3 + 44, 0.001));
  });
}
