import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/app_sheet.dart';
import 'package:suraj_anime/widget/ui/page_app_bar.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';

SmallAnimeDetail item(String t) => SmallAnimeDetail(
      title: t,
      imageUrl: '',
      detailUrl: '/$t',
      subCount: 0,
    );

Widget app(Widget home, {double width = 360, double scale = 1}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(scale),
        ),
        child: home,
      ),
    );

void main() {
  group('PageAppBar', () {
    testWidgets('title style, left aligned, no back at root', (t) async {
      await t.pumpWidget(app(Scaffold(appBar: PageAppBar(title: 'Settings'))));
      final text = t.widget<Text>(find.text('Settings'));
      expect(text.style!.fontFamily, 'Poppins');
      expect(text.style!.fontSize, 24);
      expect(text.style!.fontWeight, FontWeight.w600);
      expect(text.style!.color, AppColors.text);
      expect(t.getTopLeft(find.text('Settings')).dx, lessThanOrEqualTo(72));
      expect(find.byTooltip('Back'), findsNothing);
    });

    testWidgets('back button pops on a pushed route', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute(
                builder: (_) => Scaffold(appBar: PageAppBar(title: 'Pushed')),
              )),
              child: const Text('go'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Back'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Pushed'), findsNothing);
    });

    testWidgets('long title at 1.3x does not overflow; caption is 72',
        (t) async {
      final bar = PageAppBar(
        title: 'x' * 200,
        caption: '1.2 GB',
        actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.add))],
      );
      await t.pumpWidget(app(Scaffold(appBar: bar), scale: 1.3));
      expect(t.takeException(), isNull);
      expect(find.text('1.2 GB'), findsOneWidget);
      expect(bar.preferredSize.height, 72);
      expect(PageAppBar(title: 'a').preferredSize.height, 56);
    });

    testWidgets('transparent mode paints status strip once scrolled',
        (t) async {
      final s = ScrollController();
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            padding: EdgeInsets.only(top: 24),
          ),
          child: Scaffold(
            body: Stack(children: [
              ListView(controller: s, children: const [
                SizedBox(height: 3000),
              ]),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: PageAppBar(title: 'T', transparentUntilScroll: s),
              ),
            ]),
          ),
        ),
      ));
      Color colour() =>
          t.widget<ColoredBox>(find.byKey(PageAppBar.backgroundKey)).color;
      expect(colour().a, 0);
      s.jumpTo(200);
      await t.pump();
      expect(colour().a, 1.0);
      final r = t.getRect(find.byKey(PageAppBar.backgroundKey));
      expect(r.top, 0);
      expect(r.height, greaterThanOrEqualTo(24 + 56));
    });
  });

  group('AppSheet', () {
    testWidgets('under the app theme it has one drag handle, at its top edge',
        (t) async {
      // darkTheme turns Material's own drag handle on for every bottom
      // sheet; AppSheet draws its own, so it must not get both.
      await t.pumpWidget(MaterialApp(
        theme: darkTheme,
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => AppSheet.show(c,
                  title: 'Reading mode', child: const Text('x')),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.byType(AppSheetHandle), findsOneWidget);
      final sheetTop = t.getTopLeft(find.byType(BottomSheet)).dy;
      final handleTop = t.getTopLeft(find.byType(AppSheetHandle)).dy;
      expect(handleTop - sheetTop, lessThan(1));
    });

    testWidgets('frame', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => AppSheet.show(c,
                  title: 'Reading mode', child: const Text('x')),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      final material = t.widget<Material>(find
          .ancestor(of: find.text('x'), matching: find.byType(Material))
          .first);
      expect(material.color, AppColors.surfaceElevated);
      expect(find.byType(AppSheetHandle), findsOneWidget);
      final bar = find.descendant(
          of: find.byType(AppSheetHandle), matching: find.byType(Container));
      expect(t.getSize(bar), const Size(36, 4 + 16)); // 4 px bar + 8 px margin top and bottom
      final title = t.widget<Text>(find.text('Reading mode'));
      expect(title.style!.fontFamily, 'Poppins');
      expect(title.style!.fontSize, 16);
      expect(title.style!.fontWeight, FontWeight.w600);
      expect(find.text('x'), findsOneWidget);
    });
  });

  group('PosterCard', () {
    testWidgets('empty url, tap, badge only when given', (t) async {
      var taps = 0;
      Widget card({Widget? badge}) => app(Scaffold(
            body: PosterCard(
              imageUrl: '',
              title: 'Naruto',
              width: 112,
              height: 160,
              onTap: () => taps++,
              badge: badge,
            ),
          ));
      await t.pumpWidget(card());
      expect(t.takeException(), isNull);
      expect(
        find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == AppColors.surface),
        findsWidgets,
      );
      final title = t.widget<Text>(find.text('Naruto'));
      expect(title.style!.color, AppColors.textMuted);
      expect(title.style!.fontSize, 12);
      expect(find.text('BADGE'), findsNothing);
      await t.tap(find.text('Naruto'));
      expect(taps, 1);
      await t.pumpWidget(card(badge: const Text('BADGE')));
      expect(find.text('BADGE'), findsOneWidget);
    });
  });

  group('PosterGrid', () {
    testWidgets('columns by width', (t) async {
      for (final (w, n) in [(360.0, 3), (700.0, 4), (1000.0, 6)]) {
        late int got;
        await t.pumpWidget(app(
          Builder(builder: (c) {
            got = posterGridColumns(c);
            return const SizedBox();
          }),
          width: w,
        ));
        expect(got, n, reason: 'width $w');
      }
    });

    testWidgets('7 items, ratio and tap', (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final items = [for (var i = 1; i <= 7; i++) item('Show $i')];
      SmallAnimeDetail? tapped;
      await t.pumpWidget(app(Scaffold(
        body: PosterGrid(items: items, onTap: (i) => tapped = i),
      )));
      final box = find.byType(AspectRatio).first;
      final s = t.getSize(box);
      expect(s.width / s.height, closeTo(0.70, 0.01));
      await t.tap(find.text('Show 4'));
      expect(tapped, items[3]);
    });

    // On a tablet the grid counts its columns from the width it is given
    // (the shell's pane is narrower than the window) and its tiles stay at
    // most 150 wide. A phone keeps its three, and its four when sideways.
    Future<List<Rect>> firstRow(
      WidgetTester t,
      Size window, {
      double? box,
      bool placeholder = false,
    }) async {
      t.view.physicalSize = window;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final items = [for (var i = 1; i <= 24; i++) item('Show $i')];
      final Widget grid = placeholder
          ? const SingleChildScrollView(
              child: PosterGridPlaceholder(count: 24))
          : PosterGrid(items: items, onTap: (_) {});
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: box ?? window.width, child: grid),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
      final tiles = placeholder
          ? find.byWidgetPredicate((w) => w is Expanded && w.child is DecoratedBox)
          : find.byType(PosterCard);
      final rects = [
        for (var i = 0; i < tiles.evaluate().length; i++)
          t.getRect(tiles.at(i)),
      ];
      return rects.where((r) => r.top == rects.first.top).toList();
    }

    testWidgets('a phone has 3 columns, 16 from each edge', (t) async {
      final row = await firstRow(t, const Size(390, 844));
      expect(row.length, 3);
      expect(row.first.left, 16);
      expect(row.last.right, closeTo(390 - 16, 0.001));
      expect(row.first.width, closeTo((390 - 32 - 16) / 3, 0.001));
    });

    testWidgets('a phone turned sideways keeps its 4 columns and 16 gutter',
        (t) async {
      final row = await firstRow(t, const Size(832, 384));
      expect(row.length, 4);
      expect(row.first.left, 16);
      expect(row.last.right, closeTo(832 - 16, 0.001));
    });

    testWidgets('a 688-wide pane on an upright tablet has 5 columns',
        (t) async {
      final row = await firstRow(t, const Size(776, 1242), box: 688);
      expect(row.length, 5);
      // The tablet gutter, and tiles no wider than the cap.
      expect(row.first.left, 24);
      expect(row.last.right, closeTo(688 - 24, 0.001));
      expect(row.first.width, lessThanOrEqualTo(kTabletPosterMaxTile));
      expect(kTabletPosterMaxTile, 150);
    });

    testWidgets('Pad 7: 5 upright and 6 sideways inside the shell, 8 on a '
        'pushed page', (t) async {
      // Upright the rail is 80 wide, sideways the side bar is 220.
      expect((await firstRow(t, const Size(776, 1242), box: 776 - 80)).length,
          5);
      expect(
          (await firstRow(t, const Size(1164, 776), box: 1164 - 220)).length,
          6);
      final pushed = await firstRow(t, const Size(1164, 776));
      expect(pushed.length, 8);
      expect(pushed.first.width, lessThanOrEqualTo(150));
      // Upright, a pushed page is five as well.
      expect((await firstRow(t, const Size(776, 1242))).length, 5);
    });

    testWidgets('the same window, a narrower pane: fewer columns', (t) async {
      // The count follows the width given, not the window.
      final wide = await firstRow(t, const Size(1164, 776));
      final pane = await firstRow(t, const Size(1164, 776), box: 600);
      expect(pane.length, lessThan(wide.length));
      expect(pane.length, 4);
      // Never fewer than four on a tablet, however narrow the pane.
      expect((await firstRow(t, const Size(1164, 776), box: 320)).length, 4);
    });

    testWidgets('the loading stand-in has the grid\'s columns', (t) async {
      for (final (window, box) in [
        (const Size(390, 844), null),
        (const Size(832, 384), null),
        (const Size(776, 1242), 688.0),
        (const Size(1164, 776), 944.0),
        (const Size(1164, 776), null),
      ]) {
        final grid = await firstRow(t, window, box: box);
        final skeleton = await firstRow(t, window, box: box, placeholder: true);
        expect(skeleton.length, grid.length, reason: '$window in $box');
        expect(skeleton.first.left, grid.first.left,
            reason: '$window in $box');
        expect(skeleton.first.width, closeTo(grid.first.width, 0.001),
            reason: '$window in $box');
      }
    });

    testWidgets('a padding of the caller\'s own is kept on a tablet',
        (t) async {
      t.view.physicalSize = const Size(776, 1242);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PosterGrid(
            items: [for (var i = 1; i <= 12; i++) item('Show $i')],
            padding: const EdgeInsets.all(40),
            onTap: (_) {},
          ),
        ),
      ));
      expect(t.getRect(find.byType(PosterCard).first).left, 40);
      expect(t.getRect(find.byType(PosterCard).first).top, 40);
    });

    testWidgets('turning the tablet keeps the grid where it was scrolled',
        (t) async {
      t.view.physicalSize = const Size(776, 1242);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PosterGrid(
            controller: scroll,
            items: [for (var i = 1; i <= 200; i++) item('Show $i')],
            onTap: (_) {},
          ),
        ),
      ));
      scroll.jumpTo(600);
      await t.pump();
      t.view.physicalSize = const Size(1164, 776);
      await t.pump();
      expect(scroll.offset, 600);
      expect(t.takeException(), isNull);
    });
  });

  group('posterSize', () {
    Future<Size> at(WidgetTester t, Size window) async {
      t.view.physicalSize = window;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late Size got;
      await t.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          got = posterSize(c);
          return const SizedBox();
        }),
      ));
      return got;
    }

    testWidgets('132 x 188 on a tablet, upright or sideways', (t) async {
      expect(await at(t, const Size(776, 1242)), const Size(132, 188));
      expect(await at(t, const Size(1164, 776)), const Size(132, 188));
    });

    testWidgets('a phone is unchanged, however it is held', (t) async {
      expect(await at(t, const Size(390, 844)), const Size(112, 160));
      expect(await at(t, const Size(832, 384)), const Size(140, 200));
      expect(await at(t, const Size(915, 412)), const Size(160, 228));
    });

    testWidgets('a row of posters on a tablet: 132 wide from the 24 gutter',
        (t) async {
      t.view.physicalSize = const Size(776, 1242);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PosterRow(
            title: 'More like this',
            items: [for (var i = 1; i <= 12; i++) item('Show $i')],
            onTap: (_) {},
          ),
        ),
      ));
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 24);
      expect(first.width, 132);
      expect(t.getRect(find.text('More like this')).left, 24);
      expect(t.takeException(), isNull);
    });

    testWidgets('a row of posters on a phone: 112 wide from the 16 gutter',
        (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PosterRow(
            title: 'More like this',
            items: [for (var i = 1; i <= 12; i++) item('Show $i')],
            onTap: (_) {},
          ),
        ),
      ));
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 16);
      expect(first.width, 112);
    });
  });

  group('PosterRow', () {
    testWidgets('empty and filled', (t) async {
      await t.pumpWidget(app(Scaffold(
        body: PosterRow(title: 'Hot', items: const [], onTap: (_) {}),
      )));
      expect(find.byType(SectionHeader), findsNothing);
      await t.pumpWidget(app(Scaffold(
        body: PosterRow(title: 'Hot', items: [item('A')], onTap: (_) {}),
      )));
      expect(find.byType(SectionHeader), findsOneWidget);
      expect(find.text('Hot'), findsOneWidget);
    });
  });
}
