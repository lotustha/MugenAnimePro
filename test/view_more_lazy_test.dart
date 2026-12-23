import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/view-more/controllers/view_more_controller.dart';
import 'package:suraj_anime/app/modules/view-more/views/view_more_view.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

// The View all grid used to be a shrink-wrapped GridView inside the
// refresher's one-box body, which lays out at 1,111,111 px: every poster ever
// paged in was built, decoded and kept. These tests pin the lazy grid and the
// things it must not change: pull down, pull up, the offset when a page
// lands, the chips, the tap, the header and the tile geometry.

List<SmallAnimeDetail> _page(String prefix, CatalogueId id, int n) => [
      for (var i = 0; i < n; i++)
        SmallAnimeDetail(
          title: '$prefix$i',
          imageUrl: '',
          detailUrl:
              id == CatalogueId.hindi ? '/series/$prefix$i/' : '$prefix$i',
          subCount: 1,
          source: id.key,
        ),
    ];

class _Source implements CatalogueSource {
  _Source(this.id, this.pages);

  @override
  final CatalogueId id;

  /// 1-based page -> items; a missing page is the end.
  final Map<int, List<SmallAnimeDetail>> pages;
  final asked = <int>[];

  @override
  Future<List<SmallAnimeDetail>> browse(String api, int page) async {
    asked.add(page);
    return pages[page] ?? const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Pushes extends NavigatorObserver {
  final routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.add(route);
}

final _pushes = _Pushes();

Future<void> _frames(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Opens the page on a 360x800 phone and lets its own first refresh finish.
Future<void> _open(WidgetTester t, ViewMoreController c) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  Get.put<ViewMoreController>(c);
  _pushes.routes.clear();
  await t.pumpWidget(GetMaterialApp(
    home: const ViewMoreView(),
    navigatorObservers: [_pushes],
  ));
  await _frames(t);
}

ViewMoreController _hindiOnly(_Source hindi) => ViewMoreController(
      args: const ViewMoreArgs(
          title: 'Trending', apis: {CatalogueId.hindi: 'hin-trending'}),
      sourceById: (_) => hindi,
    );

/// The scroll position the refresher drives (its header and footer live in
/// this one).
ScrollPosition _position(WidgetTester t) => t
    .state<ScrollableState>(find
        .descendant(
            of: find.byType(SmartRefresher), matching: find.byType(Scrollable))
        .first)
    .position;

void main() {
  tearDown(Get.reset);

  testWidgets('builds the posters near the screen, not every one loaded',
      (t) async {
    final hindi =
        _Source(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 300)});
    final c = _hindiOnly(hindi);
    await _open(t, c);
    expect(c.animeList.length, 300);
    expect(find.text('h0'), findsOneWidget);
    final built = find.byType(PosterCard).evaluate().length;
    // 744 px of body is under four rows of three; with the cache extent that
    // is some twenty cards.
    expect(built, greaterThan(0));
    expect(built, lessThan(40));
  });

  testWidgets('a page landing rebuilds a screenful and keeps the offset',
      (t) async {
    final hindi = _Source(CatalogueId.hindi, {
      1: _page('h', CatalogueId.hindi, 60),
      2: _page('i', CatalogueId.hindi, 30),
    });
    final c = _hindiOnly(hindi);
    await _open(t, c);
    expect(hindi.asked, [1]);

    final position = _position(t);
    final end = position.maxScrollExtent;
    position.jumpTo(end - 200);
    await t.pump();
    await t.drag(find.byType(SmartRefresher), const Offset(0, -500));
    await t.pump();
    final atEnd = position.pixels;
    expect(atEnd, closeTo(end, 1));
    expect(find.text('h59'), findsOneWidget);
    await _frames(t);

    // Pulling up at the end asked for page 2 and it was appended...
    expect(hindi.asked, [1, 2]);
    expect(c.animeList.length, 90);
    // ...without moving what the viewer was looking at.
    expect(position.pixels, closeTo(atEnd, 1));
    expect(position.maxScrollExtent, greaterThan(atEnd + 500));
    expect(find.text('h59'), findsOneWidget);
    expect(find.byType(PosterCard).evaluate().length, lessThan(40));
    expect(t.takeException(), isNull);
  });

  testWidgets('pull down refreshes, under the same header', (t) async {
    final hindi =
        _Source(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 60)});
    await _open(t, _hindiOnly(hindi));
    expect(hindi.asked, [1]);

    final refresher = t.widget<SmartRefresher>(find.byType(SmartRefresher));
    expect(refresher.enablePullDown, isTrue);
    expect(refresher.enablePullUp, isTrue);
    final header = refresher.header;
    expect(header, isA<WaterDropMaterialHeader>());
    expect((header as WaterDropMaterialHeader).backgroundColor,
        KiroTokens.primaryContainer);
    expect(header.color, KiroTokens.onPrimaryContainer);

    await t.drag(find.byType(SmartRefresher), const Offset(0, 300));
    await _frames(t);
    expect(hindi.asked, [1, 1]);
    expect(find.text('h0'), findsOneWidget);
    expect(_position(t).pixels, closeTo(0, 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('tiles keep their place and size', (t) async {
    final hindi =
        _Source(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 60)});
    await _open(t, _hindiOnly(hindi));
    // 360 wide, 16 either side, two 8 px gaps: three 104 px tiles, each the
    // 0.70 poster plus the 28 px caption, rows 16 apart, 8 under the app bar.
    const tileHeight = 104 / kPosterAspect + kPosterCaptionHeight;
    final cards = find.byType(PosterCard);
    final appBarBottom = t.getRect(find.byType(SmartRefresher)).top;
    final first = t.getRect(cards.at(0));
    expect(first.left, 16);
    expect(first.top, closeTo(appBarBottom + 8, 0.01));
    expect(first.width, closeTo(104, 0.01));
    expect(first.height, closeTo(tileHeight, 0.01));
    expect(t.getRect(cards.at(1)).left, closeTo(16 + 104 + 8, 0.01));
    expect(t.getRect(cards.at(2)).right, closeTo(360 - 16, 0.01));
    expect(t.getRect(cards.at(3)).top,
        closeTo(appBarBottom + 8 + tileHeight + 16, 0.01));
  });

  testWidgets('a chip swaps the list; badges only on All', (t) async {
    final ani =
        _Source(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 6)});
    final hin =
        _Source(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 6)});
    final c = ViewMoreController(
      args: const ViewMoreArgs(title: 'Recently Updated', apis: {
        CatalogueId.anikoto: 'ani-recent',
        CatalogueId.hindi: 'hin-recent',
      }),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await _open(t, c);
    expect(find.byType(PosterCard), findsNWidgets(12));
    expect(find.byType(LanguageBadge), findsNWidgets(12));

    await t.tap(find.widgetWithText(KiroPill, 'Hindi'));
    await _frames(t, 5);
    expect(find.byType(PosterCard), findsNWidgets(6));
    expect(find.text('h0'), findsOneWidget);
    expect(find.text('a0'), findsNothing);
    expect(find.byType(LanguageBadge), findsNothing);

    await t.tap(find.widgetWithText(KiroPill, 'All'));
    await _frames(t, 5);
    expect(find.byType(PosterCard), findsNWidgets(12));
    expect(t.takeException(), isNull);
  });

  testWidgets('with Hindi off there are no language chips, only Sub/Dub',
      (t) async {
    final dir = Directory.systemTemp.createTempSync('gs_vm').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await t.runAsync(() => GetStorage.init('view_more_hindi_off'));
    final box = GetStorage('view_more_hindi_off');
    final store = <String, Object?>{kShowHindiKey: false};
    Get.put<HomeFilter>(HomeFilter(
      box: box,
      language: PreferredLanguage(
          read: (k) => store[k],
          write: (k, v) => store[k] = v,
          remove: store.remove),
    ));
    final ani =
        _Source(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 6)});
    final hin =
        _Source(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 6)});
    final c = ViewMoreController(
      args: const ViewMoreArgs(title: 'Recently Updated', apis: {
        CatalogueId.anikoto: 'ani-recent',
        CatalogueId.hindi: 'hin-recent',
      }),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await _open(t, c);
    expect(find.byType(KiroPill), findsNothing);
    expect(find.text('a0'), findsOneWidget);
    expect(find.text('h0'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('an empty listing says so, inside the refresher', (t) async {
    final hindi = _Source(CatalogueId.hindi, const {});
    final c = _Spy(hindi);
    await _open(t, c);
    expect(
        find.descendant(
            of: find.byType(SmartRefresher),
            matching: find.text('No anime found')),
        findsOneWidget);
    expect(find.byType(PosterCard), findsNothing);
  });

  // Last, and nothing is pumped after the tap: the detail page reaches the
  // network as soon as it is built.
  testWidgets('a tap opens that title\'s detail page', (t) async {
    final hindi =
        _Source(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 60)});
    final c = _hindiOnly(hindi);
    await _open(t, c);
    _pushes.routes.clear();
    await t.tap(find.text('h4'));
    final route = _pushes.routes.single;
    expect(route.settings.arguments, same(c.animeList[4]));
    expect(route, isA<GetPageRoute>());
    expect((route as GetPageRoute).binding, isA<AnimeDetailBinding>());
  });
}

class _Spy extends ViewMoreController {
  _Spy(_Source source)
      : super(
          args: const ViewMoreArgs(
              title: 'Trending', apis: {CatalogueId.hindi: 'hin-trending'}),
          sourceById: (_) => source,
        );

  @override
  void notifyLoadFailed() {}
}
