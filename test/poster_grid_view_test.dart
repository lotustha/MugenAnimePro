import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

// posterGridView is PosterGrid as a real GridView, for a SmartRefresher: the
// refresher only merges a child that is a ScrollView into its own scroll
// view, and anything else is laid out as one box 1,111,111 px tall.

List<SmallAnimeDetail> _items(int n) => [
      for (var i = 0; i < n; i++)
        SmallAnimeDetail(
          title: 'Show $i',
          imageUrl: '',
          detailUrl: '/anikoto/show-$i',
          subCount: 0,
          source: 'anikoto',
        ),
    ];

Future<void> _pump(WidgetTester t, double width, Widget body) async {
  t.view.physicalSize = Size(width, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: body)));
}

List<Rect> _rects(WidgetTester t) {
  final cards = find.byType(PosterCard);
  return [
    for (var i = 0; i < cards.evaluate().length; i++) t.getRect(cards.at(i)),
  ];
}

void main() {
  testWidgets('is a plain GridView: no shrink-wrap, own physics or controller',
      (t) async {
    late GridView grid;
    await _pump(
        t,
        360,
        Builder(builder: (c) {
          return grid = posterGridView(c, items: _items(3), onTap: (_) {});
        }));
    expect(grid, isA<ScrollView>());
    expect(grid.shrinkWrap, isFalse);
    // What every vertical scroll view defaults to, and what the refresher
    // falls back to by itself. A BouncingScrollPhysics here would reach the
    // refresher and take the clamp off its over-scroll.
    expect(grid.physics.runtimeType, AlwaysScrollableScrollPhysics);
    expect(grid.controller, isNull);
    expect(grid.padding, const EdgeInsets.fromLTRB(16, 8, 16, 16));
  });

  testWidgets('tiles sit exactly where PosterGrid puts them', (t) async {
    for (final width in [360.0, 700.0, 1000.0]) {
      final items = _items(14);
      await _pump(t, width, PosterGrid(items: items, onTap: (_) {}));
      final before = _rects(t);
      expect(before, isNotEmpty);
      await _pump(
          t,
          width,
          Builder(
              builder: (c) => posterGridView(c, items: items, onTap: (_) {})));
      final after = _rects(t);
      expect(after.length, before.length, reason: 'width $width');
      for (var i = 0; i < before.length; i++) {
        expect(after[i].left, closeTo(before[i].left, 0.001),
            reason: 'width $width, tile $i');
        expect(after[i].top, closeTo(before[i].top, 0.001),
            reason: 'width $width, tile $i');
        expect(after[i].width, closeTo(before[i].width, 0.001),
            reason: 'width $width, tile $i');
        expect(after[i].height, closeTo(before[i].height, 0.001),
            reason: 'width $width, tile $i');
      }
    }
  });

  testWidgets('tap and badges as PosterGrid', (t) async {
    final items = _items(5);
    SmallAnimeDetail? tapped;
    Widget grid(bool badges) => Builder(
        builder: (c) => posterGridView(c,
            items: items, showBadges: badges, onTap: (i) => tapped = i));
    await _pump(t, 360, grid(false));
    expect(find.byType(PosterCard), findsNWidgets(5));
    expect(find.byType(LanguageBadge), findsNothing);
    await t.tap(find.text('Show 3'));
    expect(tapped, same(items[3]));
    await _pump(t, 360, grid(true));
    expect(find.byType(LanguageBadge), findsNWidgets(5));
  });

  testWidgets('in a SmartRefresher it is lazy and shares one scroll view',
      (t) async {
    final refresh = RefreshController();
    addTearDown(refresh.dispose);
    await _pump(
        t,
        360,
        Builder(
            builder: (c) => SmartRefresher(
                  controller: refresh,
                  enablePullUp: true,
                  child:
                      posterGridView(c, items: _items(300), onTap: (_) {}),
                )));
    final built = find.byType(PosterCard).evaluate().length;
    expect(built, greaterThan(0));
    expect(built, lessThan(40));
    // Header, grid and footer in one scrollable: nothing nested to steal the
    // drag.
    expect(
        find.descendant(
            of: find.byType(SmartRefresher), matching: find.byType(Scrollable)),
        findsOneWidget);
    // Same tile as on its own: 104 wide, 16 in from the left.
    final first = t.getRect(find.byType(PosterCard).first);
    expect(first.left, 16);
    expect(first.top, 8);
    expect(first.width, closeTo(104, 0.001));
  });

  // On a tablet the columns come from the width the grid is given, with
  // tiles at most 150 wide; a phone keeps its counts however it is held.
  group('columns', () {
    Future<List<Rect>> firstRow(WidgetTester t, Size window,
        {double? box}) async {
      t.view.physicalSize = window;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: box ?? window.width,
              child: Builder(
                  builder: (c) =>
                      posterGridView(c, items: _items(24), onTap: (_) {})),
            ),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
      final rects = _rects(t);
      return rects.where((r) => r.top == rects.first.top).toList();
    }

    testWidgets('a phone: 3, and 4 sideways, 16 from the edge', (t) async {
      final upright = await firstRow(t, const Size(390, 844));
      expect(upright.length, 3);
      expect(upright.first.left, 16);
      final sideways = await firstRow(t, const Size(832, 384));
      expect(sideways.length, 4);
      expect(sideways.first.left, 16);
      expect(sideways.last.right, closeTo(832 - 16, 0.001));
    });

    testWidgets('a tablet: 5 in a 688 pane, 6 in a 944 pane, 8 across 1164',
        (t) async {
      final upright = await firstRow(t, const Size(776, 1242), box: 688);
      expect(upright.length, 5);
      expect(upright.first.left, 24);
      expect(upright.last.right, closeTo(688 - 24, 0.001));
      expect((await firstRow(t, const Size(1164, 776), box: 944)).length, 6);
      final pushed = await firstRow(t, const Size(1164, 776));
      expect(pushed.length, 8);
      expect(pushed.first.width, lessThanOrEqualTo(150));
    });

    testWidgets('the tablet gutter is the default padding, a padding given '
        'is kept', (t) async {
      t.view.physicalSize = const Size(776, 1242);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late GridView byDefault;
      late GridView own;
      await t.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          byDefault = posterGridView(c, items: _items(3), onTap: (_) {});
          own = posterGridView(c,
              items: _items(3),
              onTap: (_) {},
              padding: const EdgeInsets.all(40));
          return const SizedBox();
        }),
      ));
      expect(byDefault.padding, const EdgeInsets.fromLTRB(24, 8, 24, 16));
      expect(own.padding, const EdgeInsets.all(40));
    });
  });
}
