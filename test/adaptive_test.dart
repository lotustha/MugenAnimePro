import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/main.dart' show guardZeroWindow;
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/app_sheet.dart';

// The pieces every tablet layout is built from. A tablet is judged by its
// short side, so a phone turned sideways (832 x 384, a medium window) gets
// none of this.

const _phone = Size(390, 844);
const _phoneSideways = Size(832, 384);
const _tabletUpright = Size(776, 1242);
const _tabletSideways = Size(1164, 776);

void _window(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// A fresh app in a window of [size]. [surfaces] puts [tabletSurfaces] in
/// the app's builder, as `main.dart` does.
Future<void> _pump(
  WidgetTester t,
  Size size,
  Widget home, {
  bool surfaces = false,
  double textScale = 1,
}) async {
  _window(t, size);
  await t.pumpWidget(MaterialApp(
    // A new app each time: a second pump must not inherit an open sheet.
    key: UniqueKey(),
    theme: darkTheme,
    builder: (context, child) {
      final page = MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
      return surfaces ? tabletSurfaces(context, page) : page;
    },
    home: home,
  ));
}

/// A page with one button that runs [open] with a context under the
/// navigator.
Widget _opener(void Function(BuildContext) open) => Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => open(c),
            child: const Text('open'),
          ),
        ),
      ),
    );

const _longText = 'A sentence long enough to push a dialog as wide as it is '
    'allowed to go, and then some more of it so that it has to wrap onto a '
    'second and a third line on any screen there is.';

void _openSheet(BuildContext c) => showModalBottomSheet<void>(
      context: c,
      builder: (_) => const SizedBox(
        width: double.infinity,
        height: 200,
        child: Text('sheet'),
      ),
    );

void _openDialog(BuildContext c) => showDialog<void>(
      context: c,
      builder: (_) => const AlertDialog(
        title: Text('Clear history?'),
        content: Text(_longText),
      ),
    );

/// The surface a sheet or a dialog is painted on. The sheet and dialog
/// widgets themselves span the screen; the Material inside is what the user
/// sees.
Finder _surfaceOf(Type host) =>
    find.descendant(of: find.byType(host), matching: find.byType(Material)).first;

/// Drags up 300 dp from [x], 400 dp down the window, with [scroll] back at
/// the top first. Returns how far the page moved.
Future<double> _dragUp(
  WidgetTester t,
  ScrollController scroll, {
  required double x,
}) async {
  scroll.jumpTo(0);
  await t.pump();
  await t.dragFrom(Offset(x, 400), const Offset(0, -300));
  await t.pump();
  return scroll.offset;
}

void main() {
  group('CenteredColumn', () {
    Widget page({double maxWidth = kColumnMaxWidth}) => Scaffold(
          body: CenteredColumn(
            maxWidth: maxWidth,
            // As wide as it is allowed, like a list or a form.
            child: const ColoredBox(
              key: Key('child'),
              color: AppColors.surface,
              child: SizedBox(width: double.infinity, height: 100),
            ),
          ),
        );

    testWidgets('on a phone the child is passed through at full width',
        (t) async {
      for (final size in [_phone, _phoneSideways]) {
        await _pump(t, size, page());
        final r = t.getRect(find.byKey(const Key('child')));
        expect(r.left, 0, reason: '$size');
        expect(r.width, size.width, reason: '$size');
        // Nothing of its own between the page and the child.
        expect(
          find.descendant(
              of: find.byType(CenteredColumn), matching: find.byType(Align)),
          findsNothing,
          reason: '$size',
        );
        expect(
          find.descendant(
              of: find.byType(CenteredColumn),
              matching: find.byType(ConstrainedBox)),
          findsNothing,
          reason: '$size',
        );
      }
    });

    testWidgets('on a tablet it is a 640 column, centred, from the top',
        (t) async {
      expect(kColumnMaxWidth, 640);
      for (final size in [_tabletUpright, _tabletSideways]) {
        await _pump(t, size, page());
        final r = t.getRect(find.byKey(const Key('child')));
        expect(r.width, 640, reason: '$size');
        expect(r.center.dx, size.width / 2, reason: '$size');
        expect(r.top, 0, reason: '$size');
        expect(r.height, 100, reason: 'the child keeps its own height');
      }
    });

    testWidgets('the width is the caller\'s to choose', (t) async {
      expect(kListColumnMaxWidth, 720);
      await _pump(t, _tabletSideways, page(maxWidth: kListColumnMaxWidth));
      final r = t.getRect(find.byKey(const Key('child')));
      expect(r.width, 720);
      expect(r.center.dx, _tabletSideways.width / 2);
    });

    testWidgets('in a pane narrower than the cap it takes the pane',
        (t) async {
      await _pump(
        t,
        _tabletUpright,
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 500,
              child: CenteredColumn(
                child: ColoredBox(
                  key: const Key('child'),
                  color: AppColors.surface,
                  child: const SizedBox(height: 100),
                ),
              ),
            ),
          ),
        ),
      );
      final r = t.getRect(find.byKey(const Key('child')));
      expect(r.left, 0);
      expect(r.width, 500);
    });

    testWidgets('a child with its own narrow content still fills the column',
        (t) async {
      // Rows and forms lay out from the column's leading edge, as they do
      // from the screen's edge on a phone.
      await _pump(
        t,
        _tabletUpright,
        const Scaffold(
          body: CenteredColumn(
            child: Column(
              key: Key('child'),
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [Text('Short')],
            ),
          ),
        ),
      );
      final r = t.getRect(find.byKey(const Key('child')));
      expect(r.width, 640);
      expect(t.getTopLeft(find.text('Short')).dx, (776 - 640) / 2);
    });

    // It goes inside the scroll view, never around it: the scroll view keeps
    // the window's width, so the page still scrolls from the side margins,
    // where the thumbs rest on a tablet held sideways.

    testWidgets('around each row of a list: the list spans the window and '
        'scrolls from the margins', (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final home = Scaffold(
        body: ListView.builder(
          controller: scroll,
          itemCount: 100,
          itemExtent: 60,
          itemBuilder: (_, i) => CenteredColumn(
            child: ColoredBox(
              key: ValueKey('row $i'),
              color: AppColors.surface,
              child: Text('Row $i'),
            ),
          ),
        ),
      );
      _window(t, _tabletSideways);
      await t.pumpWidget(MaterialApp(theme: darkTheme, home: home));

      expect(t.getSize(find.byType(ListView)).width, 1164);
      final row = t.getRect(find.byKey(const ValueKey('row 0')));
      expect(row.width, 640);
      expect(row.center.dx, 1164 / 2);

      final fromTheColumn = await _dragUp(t, scroll, x: 1164 / 2);
      expect(fromTheColumn, greaterThan(0));
      // 40 dp from either edge is 222 dp outside the column.
      expect(await _dragUp(t, scroll, x: 40), fromTheColumn);
      expect(await _dragUp(t, scroll, x: 1164 - 40), fromTheColumn);
    });

    testWidgets('around the content of a scrolling page: the page spans the '
        'window and scrolls from the margins', (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final home = Scaffold(
        body: SingleChildScrollView(
          controller: scroll,
          child: CenteredColumn(
            child: Column(
              key: const Key('content'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 60, child: Text('Row $i')),
              ],
            ),
          ),
        ),
      );
      _window(t, _tabletSideways);
      await t.pumpWidget(MaterialApp(theme: darkTheme, home: home));

      expect(t.getSize(find.byType(SingleChildScrollView)).width, 1164);
      final content = t.getRect(find.byKey(const Key('content')));
      expect(content.width, 640);
      expect(content.center.dx, 1164 / 2);
      expect(content.height, 40 * 60, reason: 'as tall as what is in it');

      final fromTheColumn = await _dragUp(t, scroll, x: 1164 / 2);
      expect(fromTheColumn, greaterThan(0));
      expect(await _dragUp(t, scroll, x: 40), fromTheColumn);
      expect(await _dragUp(t, scroll, x: 1164 - 40), fromTheColumn);
      expect(t.takeException(), isNull);
    });

    testWidgets('a list of centred rows keeps its place when the tablet is '
        'turned', (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final home = Scaffold(
        body: ListView.builder(
          controller: scroll,
          itemCount: 100,
          itemExtent: 60,
          itemBuilder: (_, i) => CenteredColumn(child: Text('Row $i')),
        ),
      );
      _window(t, _tabletUpright);
      await t.pumpWidget(MaterialApp(theme: darkTheme, home: home));
      scroll.jumpTo(900);
      await t.pump();
      expect(find.text('Row 15'), findsOneWidget);
      expect(t.getSize(find.byType(ListView)).width, 776);
      expect(t.getTopLeft(find.text('Row 15')).dx, (776 - 640) / 2);

      t.view.physicalSize = _tabletSideways;
      await t.pump();
      expect(scroll.offset, 900);
      expect(find.text('Row 15'), findsOneWidget);
      expect(t.getSize(find.byType(ListView)).width, 1164);
      expect(t.getTopLeft(find.text('Row 15')).dx, (1164 - 640) / 2);
      expect(t.takeException(), isNull);
    });
  });

  group('columnInset', () {
    /// What [columnInset] answers for a list [available] wide in a window of
    /// [size].
    Future<double> insetAt(
      WidgetTester t,
      Size size,
      double available, {
      double? maxWidth,
    }) async {
      late double inset;
      await _pump(
        t,
        size,
        Builder(builder: (c) {
          inset = maxWidth == null
              ? columnInset(c, available)
              : columnInset(c, available, maxWidth: maxWidth);
          return const SizedBox.shrink();
        }),
      );
      return inset;
    }

    testWidgets('on a phone it is the page gutter, however it is held',
        (t) async {
      expect(await insetAt(t, _phone, 390), 16);
      expect(await insetAt(t, _phoneSideways, 832), 20);
      // Whatever the width and the cap: a phone has no column.
      expect(await insetAt(t, _phoneSideways, 832, maxWidth: 400), 20);
    });

    testWidgets('on a tablet it centres a 640 column in the width given',
        (t) async {
      expect(await insetAt(t, _tabletUpright, 776), (776 - 640) / 2);
      expect(await insetAt(t, _tabletSideways, 1164), (1164 - 640) / 2);
      // The pane beside the rail, not the window.
      expect(await insetAt(t, _tabletSideways, 944), (944 - 640) / 2);
    });

    testWidgets('the width is the caller\'s to choose', (t) async {
      expect(
        await insetAt(t, _tabletSideways, 1164, maxWidth: kListColumnMaxWidth),
        (1164 - 720) / 2,
      );
    });

    testWidgets('never under the tablet gutter, so a pane the column fills '
        'keeps its margin', (t) async {
      // 688 - 640 leaves exactly 24 a side; anything narrower is held at 24.
      expect(await insetAt(t, _tabletUpright, 688), 24);
      expect(await insetAt(t, _tabletUpright, 660), 24);
      expect(await insetAt(t, _tabletUpright, 500), 24);
    });

    testWidgets('a width that is not one yet gives the gutter', (t) async {
      // A list can be built before the window has a size (guardZeroWindow).
      for (final width in [0.0, -1.0, double.infinity, double.nan]) {
        expect(await insetAt(t, _tabletUpright, width), 24, reason: '$width');
      }
    });

    /// A lazy list whose side padding is the inset, as a page writes it.
    Widget list(ScrollController scroll) => Scaffold(
          body: LayoutBuilder(
            builder: (c, box) => ListView.builder(
              controller: scroll,
              padding: EdgeInsets.symmetric(
                horizontal: columnInset(c, box.maxWidth),
              ),
              itemCount: 100,
              itemExtent: 60,
              itemBuilder: (_, i) => ColoredBox(
                key: ValueKey('row $i'),
                color: AppColors.surface,
                child: Text('Row $i'),
              ),
            ),
          ),
        );

    testWidgets('as a lazy list\'s side padding: rows in the 640 column, the '
        'list across the window, scrolling from the margins', (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      _window(t, _tabletSideways);
      await t.pumpWidget(MaterialApp(theme: darkTheme, home: list(scroll)));

      expect(t.getSize(find.byType(ListView)).width, 1164);
      final row = t.getRect(find.byKey(const ValueKey('row 0')));
      expect(row.width, 640);
      expect(row.center.dx, 1164 / 2);

      final fromTheColumn = await _dragUp(t, scroll, x: 1164 / 2);
      expect(fromTheColumn, greaterThan(0));
      expect(await _dragUp(t, scroll, x: 40), fromTheColumn);
      expect(await _dragUp(t, scroll, x: 1164 - 40), fromTheColumn);
    });

    testWidgets('on a phone the same list has its 16 gutter', (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      _window(t, _phone);
      await t.pumpWidget(MaterialApp(theme: darkTheme, home: list(scroll)));
      final row = t.getRect(find.byKey(const ValueKey('row 0')));
      expect(row.left, 16);
      expect(row.width, 390 - 32);
    });

    testWidgets('the list keeps its place when the tablet is turned',
        (t) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      _window(t, _tabletUpright);
      await t.pumpWidget(MaterialApp(theme: darkTheme, home: list(scroll)));
      scroll.jumpTo(900);
      await t.pump();
      expect(t.getRect(find.byKey(const ValueKey('row 15'))).width, 640);

      t.view.physicalSize = _tabletSideways;
      await t.pump();
      expect(scroll.offset, 900);
      final row = t.getRect(find.byKey(const ValueKey('row 15')));
      expect(row.width, 640);
      expect(row.center.dx, 1164 / 2);
      expect(t.takeException(), isNull);
    });
  });

  group('TwoPane', () {
    Widget panes({double startWidth = 300, double? gap}) => Scaffold(
          body: gap == null
              ? TwoPane(
                  startWidth: startWidth,
                  start: const ColoredBox(
                      key: Key('start'), color: AppColors.surface),
                  end: const ColoredBox(
                      key: Key('end'), color: AppColors.surfaceElevated),
                )
              : TwoPane(
                  startWidth: startWidth,
                  gap: gap,
                  start: const ColoredBox(
                      key: Key('start'), color: AppColors.surface),
                  end: const ColoredBox(
                      key: Key('end'), color: AppColors.surfaceElevated),
                ),
        );

    Finder hairline() => find.descendant(
          of: find.byType(TwoPane),
          matching: find.byWidgetPredicate(
              (w) => w is ColoredBox && w.color == AppColors.border),
        );

    testWidgets('start is exactly startWidth, end takes the rest', (t) async {
      for (final size in [_tabletUpright, _tabletSideways]) {
        await _pump(t, size, panes());
        final start = t.getRect(find.byKey(const Key('start')));
        final end = t.getRect(find.byKey(const Key('end')));
        expect(start.left, 0, reason: '$size');
        expect(start.width, 300, reason: '$size');
        // The line, then the 24 gap.
        expect(end.left, 300 + 1 + 24, reason: '$size');
        expect(end.right, size.width, reason: '$size');
        // Both panes are as tall as the page: each can scroll on its own.
        expect(start.height, size.height, reason: '$size');
        expect(end.height, size.height, reason: '$size');
      }
    });

    testWidgets('one 1-dp line in the border colour between them', (t) async {
      await _pump(t, _tabletUpright, panes());
      expect(hairline(), findsOneWidget);
      final line = t.getRect(hairline());
      expect(line.left, 300);
      expect(line.width, 1);
      expect(line.height, _tabletUpright.height);
    });

    testWidgets('the gap is the caller\'s', (t) async {
      await _pump(t, _tabletUpright, panes(startWidth: 340, gap: 0));
      expect(t.getRect(find.byKey(const Key('start'))).width, 340);
      expect(t.getRect(find.byKey(const Key('end'))).left, 341);
    });

    testWidgets('it does not choose a breakpoint of its own', (t) async {
      // The caller decides when two panes fit; asked on a phone, it still
      // splits.
      await _pump(t, _phone, panes(startWidth: 150));
      expect(t.getRect(find.byKey(const Key('start'))).width, 150);
      expect(t.getRect(find.byKey(const Key('end'))).left, 175);
      expect(t.takeException(), isNull);
    });

    testWidgets('right to left, start is on the right', (t) async {
      await _pump(
        t,
        _tabletUpright,
        Directionality(textDirection: TextDirection.rtl, child: panes()),
      );
      final start = t.getRect(find.byKey(const Key('start')));
      final end = t.getRect(find.byKey(const Key('end')));
      expect(start.right, 776);
      expect(start.width, 300);
      expect(end.left, 0);
      expect(end.right, 776 - 300 - 1 - 24);
    });

    testWidgets('each pane scrolls on its own, and a short window scrolls '
        'instead of overflowing', (t) async {
      Widget list(String name) => ListView.builder(
            key: Key(name),
            itemCount: 60,
            itemExtent: 50,
            itemBuilder: (_, i) => Text('$name $i'),
          );
      // A tablet with the keyboard up, or a short free-form window.
      await _pump(
        t,
        const Size(1164, 600),
        Scaffold(
          body: TwoPane(
              startWidth: 300, start: list('start'), end: list('end')),
        ),
      );
      expect(t.takeException(), isNull);
      final before = t.getTopLeft(find.text('start 0'));
      await t.drag(find.byKey(const Key('end')), const Offset(0, -400));
      await t.pump();
      expect(find.text('end 0'), findsNothing);
      expect(t.getTopLeft(find.text('start 0')), before);
      await t.drag(find.byKey(const Key('start')), const Offset(0, -400));
      await t.pump();
      expect(find.text('start 0'), findsNothing);
    });

    testWidgets('turning the tablet keeps both panes where they were',
        (t) async {
      final start = ScrollController();
      final end = ScrollController();
      addTearDown(start.dispose);
      addTearDown(end.dispose);
      Widget list(ScrollController c) => ListView.builder(
            controller: c,
            itemCount: 100,
            itemExtent: 50,
            itemBuilder: (_, i) => Text('row $i'),
          );
      _window(t, _tabletUpright);
      await t.pumpWidget(MaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: TwoPane(
              startWidth: 300, start: list(start), end: list(end)),
        ),
      ));
      start.jumpTo(200);
      end.jumpTo(1500);
      await t.pump();

      t.view.physicalSize = _tabletSideways;
      await t.pump();
      expect(start.offset, 200);
      expect(end.offset, 1500);
      expect(t.takeException(), isNull);
    });
  });

  group('columnsForWidth', () {
    int posters(double width) =>
        columnsForWidth(width, maxTile: 150, gap: 8, min: 4);

    test('the smallest count whose tile is at most maxTile', () {
      expect(posters(688), 5);
      expect(posters(1116), 8);
      expect(posters(300), 4);
    });

    test('a Pad 7 sideways inside the shell: six posters', () {
      // The pane is 944 (1164 less the 220 side bar); the grid's tiles share
      // what is left inside its gutters, 24 or 16 a side.
      expect(posters(944 - 48), 6);
      expect(posters(944 - 32), 6);
      // The bare 944 would make six tiles 150.67 wide: over the cap, so
      // seven.
      expect(posters(944), 7);
    });

    test('a tile of exactly maxTile is allowed', () {
      // 6 x 150 + 5 x 8.
      expect(posters(940), 6);
      expect(posters(940.5), 7);
    });

    test('never fewer than min', () {
      expect(posters(0), 4);
      expect(posters(100), 4);
      expect(columnsForWidth(390, maxTile: 200, gap: 8, min: 2), 2);
    });

    test('grows with the width and no tile is over the cap', () {
      var previous = 0;
      for (var w = 320.0; w <= 2000; w += 7) {
        final n = posters(w);
        expect(n, greaterThanOrEqualTo(previous), reason: 'width $w');
        final tile = (w - 8 * (n - 1)) / n;
        expect(tile, lessThanOrEqualTo(150), reason: 'width $w');
        if (n > 4) {
          // One fewer would have been too wide: it is the smallest count.
          final wider = (w - 8 * (n - 2)) / (n - 1);
          expect(wider, greaterThan(150), reason: 'width $w');
        }
        previous = n;
      }
    });

    test('a width that is not a number yet gives min, not a hang', () {
      // A grid can be asked before the window has a size.
      expect(posters(double.infinity), 4);
      expect(posters(double.nan), 4);
      expect(posters(-20), 4);
    });

    test('wallpapers: at most 200 wide', () {
      int walls(double width) =>
          columnsForWidth(width, maxTile: 200, gap: 8, min: 3);
      expect(walls(696 - 48), 4);
      expect(walls(944 - 48), 5);
    });
  });

  group('tabletSurfaces: bottom sheets', () {
    Future<Rect> sheet(WidgetTester t, Size size,
        {required bool surfaces}) async {
      await _pump(t, size, _opener(_openSheet), surfaces: surfaces);
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return t.getRect(_surfaceOf(BottomSheet));
    }

    testWidgets('on a tablet a sheet is at most 560 wide, centred',
        (t) async {
      expect(kTabletSheetMaxWidth, 560);
      for (final size in [_tabletUpright, _tabletSideways]) {
        final r = await sheet(t, size, surfaces: true);
        expect(r.width, 560, reason: '$size');
        expect(r.center.dx, size.width / 2, reason: '$size');
        expect(r.bottom, size.height, reason: '$size');
      }
    });

    testWidgets('on a phone a sheet is the full width', (t) async {
      final r = await sheet(t, _phone, surfaces: true);
      expect(r.left, 0);
      expect(r.width, 390);
    });

    testWidgets('a phone turned sideways keeps the width it has today',
        (t) async {
      // Material's own cap for a sheet is 640; ours must not reach a phone.
      final before = await sheet(t, _phoneSideways, surfaces: false);
      final after = await sheet(t, _phoneSideways, surfaces: true);
      expect(before.width, 640);
      expect(after, before);
    });

    testWidgets('the kit sheet is covered without a change of its own',
        (t) async {
      await _pump(
        t,
        _tabletSideways,
        _opener((c) => AppSheet.show<void>(c,
            title: 'Reading mode',
            child: const SizedBox(height: 120, width: double.infinity))),
        surfaces: true,
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      final r = t.getRect(_surfaceOf(BottomSheet));
      expect(r.width, 560);
      expect(r.center.dx, _tabletSideways.width / 2);
    });

    testWidgets('an open sheet stays open and re-centres when the tablet is '
        'turned', (t) async {
      _window(t, _tabletUpright);
      await t.pumpWidget(MaterialApp(
        theme: darkTheme,
        builder: tabletSurfaces,
        home: _opener((c) => showModalBottomSheet<void>(
              context: c,
              builder: (_) => const SizedBox(
                width: double.infinity,
                height: 200,
                child: TextField(),
              ),
            )),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'typed');
      expect(t.getRect(_surfaceOf(BottomSheet)).center.dx, 776 / 2);

      t.view.physicalSize = _tabletSideways;
      await t.pumpAndSettle();
      expect(find.text('typed'), findsOneWidget);
      final r = t.getRect(_surfaceOf(BottomSheet));
      expect(r.width, 560);
      expect(r.center.dx, 1164 / 2);
      expect(t.takeException(), isNull);
    });
  });

  group('tabletSurfaces: dialogs', () {
    Future<Rect> dialog(WidgetTester t, Size size,
        {required bool surfaces, double textScale = 1}) async {
      await _pump(t, size, _opener(_openDialog),
          surfaces: surfaces, textScale: textScale);
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return t.getRect(_surfaceOf(Dialog));
    }

    testWidgets('on a tablet a dialog is at most 480 wide, centred',
        (t) async {
      expect(kTabletDialogMaxWidth, 480);
      for (final size in [_tabletUpright, _tabletSideways]) {
        final r = await dialog(t, size, surfaces: true);
        expect(r.width, 480, reason: '$size');
        expect(r.center.dx, size.width / 2, reason: '$size');
        // Without the cap it ran to 40 dp from each edge.
        final before = await dialog(t, size, surfaces: false);
        expect(before.width, size.width - 80, reason: '$size');
      }
    });

    testWidgets('a phone, upright or sideways, keeps the width it has today',
        (t) async {
      for (final size in [_phone, _phoneSideways]) {
        final before = await dialog(t, size, surfaces: false);
        final after = await dialog(t, size, surfaces: true);
        expect(before.width, size.width - 80, reason: '$size');
        expect(after, before, reason: '$size');
      }
    });

    testWidgets('a short dialog keeps Material\'s 280 floor', (t) async {
      await _pump(
        t,
        _tabletSideways,
        _opener((c) => showDialog<void>(
            context: c,
            builder: (_) => const AlertDialog(content: Text('Ok?')))),
        surfaces: true,
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(t.getRect(_surfaceOf(Dialog)).width, 280);
    });

    testWidgets('large text wraps inside the cap instead of overflowing',
        (t) async {
      for (final scale in [1.3, 2.0]) {
        final r =
            await dialog(t, _tabletSideways, surfaces: true, textScale: scale);
        expect(r.width, 480, reason: 'scale $scale');
        expect(t.takeException(), isNull, reason: 'scale $scale');
      }
    });
  });

  group('tabletSurfaces: the app theme', () {
    testWidgets('on a phone the page is handed back as it came', (t) async {
      for (final size in [_phone, _phoneSideways]) {
        const child = SizedBox(key: Key('page'));
        late Widget out;
        await _pump(
          t,
          size,
          Builder(builder: (c) {
            out = tabletSurfaces(c, child);
            return const SizedBox();
          }),
        );
        expect(out, same(child), reason: '$size');
      }
    });

    testWidgets('on a tablet only the two widths change', (t) async {
      late ThemeData outer;
      late ThemeData inner;
      _window(t, _tabletUpright);
      await t.pumpWidget(MaterialApp(
        theme: darkTheme,
        builder: (context, child) {
          outer = Theme.of(context);
          return tabletSurfaces(context, child);
        },
        home: Builder(builder: (c) {
          inner = Theme.of(c);
          return const SizedBox();
        }),
      ));
      expect(outer.bottomSheetTheme.constraints, isNull);
      expect(outer.dialogTheme.constraints, isNull);
      expect(inner.bottomSheetTheme.constraints,
          const BoxConstraints(maxWidth: 560));
      expect(inner.dialogTheme.constraints,
          const BoxConstraints(minWidth: 280, maxWidth: 480));
      // Everything else is the app theme's.
      expect(
        inner.copyWith(
          bottomSheetTheme: outer.bottomSheetTheme,
          dialogTheme: outer.dialogTheme,
        ),
        outer,
      );
      expect(inner.bottomSheetTheme.backgroundColor,
          darkTheme.bottomSheetTheme.backgroundColor);
      expect(inner.bottomSheetTheme.showDragHandle,
          darkTheme.bottomSheetTheme.showDragHandle);
      expect(inner.dialogTheme.shape, darkTheme.dialogTheme.shape);
    });

    testWidgets('with no page it is an empty box, never a throw', (t) async {
      late Widget phoneOut;
      await _pump(
        t,
        _phone,
        Builder(builder: (c) {
          phoneOut = tabletSurfaces(c, null);
          return const SizedBox();
        }),
      );
      expect(phoneOut, isA<SizedBox>());
    });

    testWidgets('around the zero-window guard: a 0x0 window is still held '
        'back', (t) async {
      for (final size in [Size.zero, _phone, _tabletSideways]) {
        late Widget out;
        await t.pumpWidget(MediaQuery(
          data: MediaQueryData(size: size),
          child: Theme(
            data: darkTheme,
            child: Builder(builder: (c) {
              out = tabletSurfaces(c, guardZeroWindow(c, const Text('page')));
              return const SizedBox();
            }),
          ),
        ));
        if (size == Size.zero) {
          expect(out, isA<ColoredBox>());
        } else if (size == _phone) {
          expect(out, isA<Text>());
        } else {
          expect(out, isA<Theme>());
        }
      }
    });

    test('main.dart composes the two in the builder of the app', () {
      // `flutter test` runs from the package root. The builder is a closure
      // inside main(), out of a widget test's reach, so its text is pinned.
      final source = File('lib/main.dart').readAsStringSync();
      expect(
        RegExp(r'builder:\s*\(context,\s*child\)\s*=>\s*'
                r'tabletSurfaces\(\s*context,\s*'
                r'guardZeroWindow\(context,\s*child\),?\s*\)')
            .hasMatch(source),
        isTrue,
      );
    });

    testWidgets('a window shrunk under 600 and back keeps what was typed',
        (t) async {
      // A tablet in split screen crosses the tablet line while a page is
      // open.
      _window(t, _tabletUpright);
      await t.pumpWidget(MaterialApp(
        theme: darkTheme,
        builder: tabletSurfaces,
        home: const Scaffold(body: Center(child: TextField())),
      ));
      await t.enterText(find.byType(TextField), 'typed');
      final state = t.state(find.byType(TextField));
      bool focused() =>
          t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
      expect(focused(), isTrue);

      t.view.physicalSize = const Size(500, 1242);
      await t.pump();
      expect(find.text('typed'), findsOneWidget);
      expect(t.state(find.byType(TextField)), same(state));
      expect(focused(), isTrue);

      t.view.physicalSize = _tabletSideways;
      await t.pump();
      expect(find.text('typed'), findsOneWidget);
      expect(t.state(find.byType(TextField)), same(state));
      expect(focused(), isTrue);
    });
  });

  group('tabletSurfaces: sheets and dialogs opened through GetX', () {
    tearDown(Get.reset);

    Future<void> pumpGet(WidgetTester t, Size size) async {
      _window(t, size);
      await t.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        builder: tabletSurfaces,
        home: const Scaffold(body: SizedBox.shrink()),
      ));
    }

    testWidgets('Get.bottomSheet is capped on a tablet, not on a phone',
        (t) async {
      await pumpGet(t, _tabletSideways);
      Get.bottomSheet<void>(const SizedBox(
          width: double.infinity, height: 200, child: Text('sheet')));
      await t.pumpAndSettle();
      final r = t.getRect(_surfaceOf(BottomSheet));
      expect(r.width, 560);
      expect(r.center.dx, 1164 / 2);
    });

    testWidgets('Get.bottomSheet on a phone is the full width', (t) async {
      await pumpGet(t, _phone);
      Get.bottomSheet<void>(const SizedBox(
          width: double.infinity, height: 200, child: Text('sheet')));
      await t.pumpAndSettle();
      expect(t.getRect(_surfaceOf(BottomSheet)).width, 390);
    });

    testWidgets('Get.dialog is capped on a tablet', (t) async {
      await pumpGet(t, _tabletUpright);
      Get.dialog<void>(const AlertDialog(content: Text(_longText)));
      await t.pumpAndSettle();
      final r = t.getRect(_surfaceOf(Dialog));
      expect(r.width, 480);
      expect(r.center.dx, 776 / 2);
    });
  });
}
