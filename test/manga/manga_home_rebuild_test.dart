import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_sections.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_view.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_search_results.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';

import 'fake_manga_api.dart';

// What a page of an endless manga grid costs: the tiles already on the page
// are not built again, on the Manga tab or in search results.

/// A card that counts how often a tile is built from it: [MangaCardTile]
/// reads the title once per build, and nothing else on these pages does.
class _CountedCard extends MangaCard {
  _CountedCard(String slug, {super.thumbnail = ''})
      : super(id: slug, slug: slug, title: 'Title $slug', status: 'Ongoing');

  static int builds = 0;

  @override
  String get title {
    builds++;
    return super.title;
  }
}

List<MangaCard> _cards(String prefix, int n) =>
    [for (var i = 0; i < n; i++) _CountedCard('$prefix$i')];

/// Holds every page after the first until the test opens [gate].
class _GatedApi extends FakeMangaApi {
  Completer<void>? gate;

  /// Search pages, 1-based.
  Map<int, List<MangaCard>> searchPages = const {};

  @override
  Future<MangaPage<MangaCard>> popularPage({int page = 1}) async {
    if (page > 1) await gate?.future;
    return super.popularPage(page: page);
  }

  @override
  Future<MangaPage<MangaCard>> searchPage(MangaSearchQuery query,
      {int page = 1}) async {
    searchCalls.add('${query.q}#$page');
    if (page > 1) await gate?.future;
    final items = searchPages[page] ?? const <MangaCard>[];
    return MangaPage(items, hasNextPage: searchPages.containsKey(page + 1));
  }
}

void _phone(WidgetTester tester) {
  // Tall: the hero and the shelves sit above the grid.
  tester.view.physicalSize = const Size(1080, 8000);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final _tiles = find.byType(MangaCardTile, skipOffstage: false);
final _spinner = find.byType(CircularProgressIndicator, skipOffstage: false);

/// How many repaint boundaries sit between [tile] and the list holding it.
int _boundaries(Finder tile, Finder list) => find
    .ancestor(
        of: tile,
        matching:
            find.descendant(of: list, matching: find.byType(RepaintBoundary)))
    .evaluate()
    .length;

void main() {
  setUp(() {
    Get.reset();
    ImageHeaders.clear();
    _CountedCard.builds = 0;
  });
  tearDown(() {
    Get.reset();
    ImageHeaders.clear();
  });

  group('manga home', () {
    Future<_GatedApi> pump(WidgetTester tester) async {
      _phone(tester);
      final api = _GatedApi()
        ..homeData =
            MangaHomeData(trending: _cards('t', 3), recent: _cards('r', 3))
        ..popular = _cards('a', 6)
        ..popularHasNext = true
        ..morePages = {2: _cards('b', 6)};
      Get.put<MangaApi>(api);
      Get.put(MangaHomeController());
      await tester.pumpWidget(const GetMaterialApp(home: MangaHomeView()));
      await _settle(tester);
      return api;
    }

    setUp(() => featuredMayAdvanceOverride = () => false);
    tearDown(() => featuredMayAdvanceOverride = null);

    testWidgets('a page of Popular builds its own tiles and no other',
        (tester) async {
      final api = await pump(tester);
      final c = Get.find<MangaHomeController>();
      expect(find.text('Title a0'), findsOneWidget);
      // The hero and the Trending row.
      expect(find.text('Title t0'), findsNWidgets(2));
      final mounted = _tiles.evaluate().length;
      // The popular grid's (the shelves above draw their own cards).
      expect(mounted, 6);
      final built = _CountedCard.builds;

      // The request goes out: the footer spins, nothing else changes.
      api.gate = Completer<void>();
      c.loadMorePopular();
      await tester.pump();
      expect(c.popularMore.loading.value, isTrue);
      expect(_spinner, findsOneWidget);
      expect(_CountedCard.builds - built, 0);

      // The page lands: only the tiles it adds are built.
      api.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(_spinner, findsNothing);
      final added = _tiles.evaluate().length - mounted;
      expect(added, greaterThan(0));
      expect(_CountedCard.builds - built, added);
      expect(find.text('Title b0', skipOffstage: false), findsOneWidget);
    });

    testWidgets('a failed page shows the retry, and retrying loads it',
        (tester) async {
      final api = await pump(tester);
      final c = Get.find<MangaHomeController>();
      PagedFooter footer() => tester
          .widget<PagedFooter>(find.byType(PagedFooter, skipOffstage: false));
      expect(footer().error, isNull);

      api.popularFails = true;
      c.loadMorePopular();
      await tester.pump();
      await tester.pump();
      expect(footer().loading, isFalse);
      expect(footer().error, isNotNull);
      expect(find.text('Couldn’t load more · Retry', skipOffstage: false),
          findsOneWidget);

      api.popularFails = false;
      footer().onRetry();
      await tester.pump();
      await tester.pump();
      expect(footer().error, isNull);
      expect(find.text('Title b0', skipOffstage: false), findsOneWidget);
    });

    testWidgets('a refresh with new cards builds the tiles again',
        (tester) async {
      final api = await pump(tester);
      final c = Get.find<MangaHomeController>();
      // Same slugs, new data: the tiles must show it.
      api.popular = [
        for (var i = 0; i < 6; i++)
          MangaCard(
              id: 'a$i',
              slug: 'a$i',
              title: 'Renamed a$i',
              thumbnail: '',
              status: 'Ongoing'),
      ];
      unawaited(c.refreshAll());
      await _settle(tester);
      expect(find.text('Renamed a0'), findsOneWidget);
      expect(find.text('Title a0'), findsNothing);
    });

    testWidgets('each tile sits in the one repaint boundary its list gives it',
        (tester) async {
      await pump(tester);
      final gridTile = find.byKey(const ValueKey('a0'));
      expect(tester.widget(gridTile), isA<MangaCardTile>());
      expect(_boundaries(gridTile, find.byType(SliverGrid)), 1);

      final rail = find.descendant(
          of: find.byKey(const ValueKey('manga-latest')),
          matching: find.byType(ListView));
      final railCard = find
          .descendant(of: rail, matching: find.byType(MangaUpdateCard))
          .first;
      expect(_boundaries(railCard, rail), 1);
    });
  });

  group('manga search results', () {
    Future<_GatedApi> pump(WidgetTester tester) async {
      _phone(tester);
      final api = _GatedApi()
        ..searchPages = {1: _cards('a', 6), 2: _cards('b', 6)};
      Get.put<MangaApi>(api);
      await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(
              body: MangaSearchResults(query: MangaSearchQuery(q: 'solo')))));
      await _settle(tester);
      return api;
    }

    testWidgets('a page of results builds its own tiles and no other',
        (tester) async {
      final api = await pump(tester);
      expect(find.text('Title a0'), findsOneWidget);
      final mounted = _tiles.evaluate().length;
      expect(mounted, 6);
      final built = _CountedCard.builds;

      // Pulling at the end of the list asks for the next page.
      api.gate = Completer<void>();
      await tester.drag(
          find.byKey(const ValueKey('manga-search-results')),
          const Offset(0, -60));
      await tester.pump();
      expect(api.searchCalls, ['solo#1', 'solo#2']);
      expect(_spinner, findsOneWidget);
      expect(_CountedCard.builds - built, 0);

      api.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(_spinner, findsNothing);
      final added = _tiles.evaluate().length - mounted;
      expect(added, greaterThan(0));
      expect(_CountedCard.builds - built, added);
      expect(find.text('Title b0', skipOffstage: false), findsOneWidget);
      // The overscroll effect runs out.
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('each tile sits in the one repaint boundary the grid gives it',
        (tester) async {
      await pump(tester);
      final tile = find.byKey(const ValueKey('a0'));
      expect(tester.widget(tile), isA<MangaCardTile>());
      expect(_boundaries(tile, find.byType(SliverGrid)), 1);
    });
  });

  group('a card tile', () {
    Future<void> pump(WidgetTester tester, MangaCard m,
            {bool showLatest = false}) =>
        tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: SizedBox(
                    width: 120,
                    height: 240,
                    child: MangaCardTile(m: m, showLatest: showLatest)))));

    testWidgets('is built once for the same card, again for another',
        (tester) async {
      final a = _CountedCard('a');
      await pump(tester, a);
      await pump(tester, a);
      expect(_CountedCard.builds, 1);
      await pump(tester, _CountedCard('b'));
      expect(_CountedCard.builds, 2);
      expect(find.text('Title b'), findsOneWidget);
      expect(find.text('Title a'), findsNothing);
    });

    testWidgets('follows a changed badge choice', (tester) async {
      final m = MangaCard(
          id: 'a',
          slug: 'a',
          title: 'A',
          thumbnail: '',
          status: 'Ongoing',
          latestChapter: MangaLatestChapter(id: 'a-c', number: '7'));
      await pump(tester, m);
      expect(find.text('Ongoing'), findsOneWidget);
      await pump(tester, m, showLatest: true);
      expect(find.text('Ongoing'), findsNothing);
      expect(find.text('Ch 7'), findsOneWidget);
    });

    testWidgets('remounts its cover when the CDN headers arrive later',
        (tester) async {
      const url = 'https://covers.example.test/a.jpg';
      final m = _CountedCard('a', thumbnail: url);
      Key? coverKey() => tester
          .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .key;
      await pump(tester, m);
      expect(coverKey(), const ValueKey('$url#false'));
      ImageHeaders.register({
        'imageHeaders': {'Referer': 'https://example.test/'},
        'thumbnail': url,
      });
      await pump(tester, m);
      expect(coverKey(), const ValueKey('$url#true'));
      await tester.pumpWidget(const SizedBox());
    });
  });
}
