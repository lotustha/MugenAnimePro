import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/scroll_safety.dart';

// Turning a tablet on the watch page swaps the page's episode list (one
// scroll view with the now-playing block above the rows) for the rail (a
// scroll view that is only the rows), and back. They are two scroll views on
// two controllers, so each used to start at the top. The row that was first
// in the one that leaves is handed to the one that arrives.
//
// The watch page itself hosts a platform video view and cannot be pumped
// here. What it adds to its two list layouts is the mixin under test, so the
// stand-in below is laid out the way the page is (one Flex whose second
// child swaps) and uses the same mixin, note and measuring function.

const _phoneUpright = Size(384, 832);
const _phoneSideways = Size(832, 384);
const _tabletUpright = Size(776, 1242);
const _tabletSideways = Size(1164, 776);

const _row = 68.0;

/// Now playing, servers and the action card: what sits above the rows on the
/// upright page.
const _above = 250.0;
const _jumpField = 56.0;
const _listTop = _above + _jumpField;

/// What the page's controller holds: the two scroll controllers and the note.
class _Lists {
  final page = ScrollController();
  final pane = ScrollController();
  int rows = 100;
  int playing = 40;

  /// False stands for the grid of numbers, or the spinner while a season
  /// loads: a list is on screen but it is not one row per episode.
  bool showingRows = true;

  /// The player fills the window. The rail gives way to the page then, as
  /// on the real page, with no height left for it.
  final fullscreen = ValueNotifier(false);

  /// Which layouts were told a position had been carried to them.
  final carried = <String>[];

  /// Stands for the real page's own way of opening: once per mount it brings
  /// the playing episode into view, unless a position was just carried to it
  /// (and then it does not move when that row is already in view). Off for
  /// the tests that are only about the carried row.
  bool pageReveals = false;

  /// How many times that reveal ran, whether or not it moved the page.
  int reveals = 0;

  late final handoff = EpisodeListHandoff(
    rowHeight: _row,
    rowCount: () => showingRows ? rows : 0,
    playingRow: () => playing,
  );

  void dispose() {
    page.dispose();
    pane.dispose();
    fullscreen.dispose();
  }
}

/// The watch page's body in outline: the player is child 0 of one Flex, and
/// child 1 is the rail when the window is wider than tall and the player
/// does not fill it, else the page.
class _Body extends StatelessWidget {
  final _Lists lists;
  const _Body(this.lists);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      return ValueListenableBuilder<bool>(
        valueListenable: lists.fullscreen,
        builder: (context, fullscreen, _) {
          final sideways = constraints.maxWidth > constraints.maxHeight;
          final twoPane = sideways && !fullscreen;
          final railWidth = twoPane ? 320.0 : 0.0;
          final paneWidth = constraints.maxWidth - railWidth;
          return Flex(
            direction: twoPane ? Axis.horizontal : Axis.vertical,
            children: [
              SizedBox(
                width: paneWidth,
                height: twoPane || fullscreen
                    ? constraints.maxHeight
                    : paneWidth * 9 / 16,
                child: const _Player(),
              ),
              if (twoPane)
                SizedBox(
                  width: railWidth,
                  height: constraints.maxHeight,
                  child: _Pane(lists),
                )
              else
                Expanded(child: _Page(lists)),
            ],
          );
        },
      );
    });
  }
}

class _Player extends StatefulWidget {
  const _Player();

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}

Widget _rows(_Lists lists) => SliverFixedExtentList(
      itemExtent: _row,
      delegate: SliverChildBuilderDelegate(
        (_, i) => Text('Episode ${i + 1}'),
        childCount: lists.rows,
      ),
    );

class _Page extends StatefulWidget {
  final _Lists lists;
  const _Page(this.lists);

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with EpisodeListHandoffState<_Page> {
  final _jumpFieldKey = GlobalKey();

  @override
  EpisodeListHandoff get listHandoff => widget.lists.handoff;

  @override
  ScrollController get listScroll => widget.lists.page;

  @override
  double? get listLeadingExtent =>
      scrollExtentThrough(_jumpFieldKey.currentContext);

  /// As on the real page: it shows the playing episode itself when it opens.
  @override
  bool get revealsPlayingItself => true;

  bool _carried = false;

  @override
  void onListCarried() {
    _carried = true;
    widget.lists.carried.add('page');
  }

  @override
  void initState() {
    // The mixin asks for its frame callback first, as it does on the real
    // page, so the reveal below knows whether a position was carried here.
    super.initState();
    if (!widget.lists.pageReveals) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _carried) return;
      final lists = widget.lists;
      lists.reveals++;
      final position = lists.page.position;
      // The real one animates to the same target (listScrollTarget).
      final target = listScrollTarget(
        listTop: listLeadingExtent ?? double.nan,
        index: lists.playing,
        rowHeight: _row,
        viewport: position.viewportDimension,
        maxExtent: position.maxScrollExtent,
        pixels: position.pixels,
      );
      if (target != null) position.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: widget.lists.page,
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: _above)),
        SliverToBoxAdapter(
          child: KeyedSubtree(
            key: _jumpFieldKey,
            child: const SizedBox(height: _jumpField),
          ),
        ),
        _rows(widget.lists),
      ],
    );
  }
}

class _Pane extends StatefulWidget {
  final _Lists lists;
  const _Pane(this.lists);

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> with EpisodeListHandoffState<_Pane> {
  @override
  EpisodeListHandoff get listHandoff => widget.lists.handoff;

  @override
  ScrollController get listScroll => widget.lists.pane;

  @override
  double? get listLeadingExtent => 0;

  @override
  void onListCarried() => widget.lists.carried.add('pane');

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: widget.lists.pane,
      slivers: [_rows(widget.lists)],
    );
  }
}

void _window(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
}

Future<_Lists> _open(
  WidgetTester t,
  Size size, {
  int rows = 100,
  int playing = 40,
  bool pageReveals = false,
}) async {
  _window(t, size);
  addTearDown(t.view.reset);
  final lists = _Lists()
    ..rows = rows
    ..playing = playing
    ..pageReveals = pageReveals;
  addTearDown(lists.dispose);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: _Body(lists))));
  await t.pump();
  return lists;
}

/// Turns the device: the window changes shape and the frame that follows
/// swaps the list layout. The second pump lays out the position the arriving
/// layout jumped to after its first frame.
Future<void> _turn(WidgetTester t, Size size) async {
  _window(t, size);
  await t.pump();
  await t.pump();
}

void main() {
  group('handoffScrollTarget', () {
    double? target({
      required int? remembered,
      int playing = 40,
      int count = 100,
      double leading = 0,
      double viewport = 600,
      double maxExtent = 6200,
      double pixels = 0,
    }) =>
        handoffScrollTarget(
          remembered: remembered,
          playing: playing,
          count: count,
          leadingExtent: leading,
          rowHeight: _row,
          viewport: viewport,
          maxExtent: maxExtent,
          pixels: pixels,
        );

    test('a remembered row goes to the top edge, where it was', () {
      expect(target(remembered: 12), 12 * _row);
      expect(target(remembered: 12, leading: 306), 306 + 12 * _row);
    });

    test('the remembered row wins over the playing row', () {
      expect(target(remembered: 3, playing: 80), 3 * _row);
    });

    test('nothing remembered: the playing row, a third of the way down', () {
      expect(target(remembered: null, playing: 40), 40 * _row - 200);
      expect(
        target(remembered: null, playing: 40, leading: 306),
        306 + 40 * _row - 200,
      );
      // The same answer the rail gives when an episode starts.
      expect(
        target(remembered: null, playing: 40),
        paneScrollTarget(
            index: 40,
            rowHeight: _row,
            viewport: 600,
            maxExtent: 6200,
            pixels: 0),
      );
    });

    test('nothing remembered and the playing row already in view: stay', () {
      expect(target(remembered: null, playing: 2), isNull);
    });

    test('nothing remembered and nothing playing: stay', () {
      expect(target(remembered: null, playing: -1), isNull);
      expect(target(remembered: null, playing: 100), isNull);
    });

    test('held inside the scroll range', () {
      expect(target(remembered: 99, maxExtent: 400), 400);
      expect(target(remembered: 0, leading: 306, maxExtent: 0), 0);
    });

    test('a row the list no longer has is the last row', () {
      expect(target(remembered: 250, count: 10), 9 * _row);
    });

    test('no rows, or a measurement that is not a number: no target', () {
      expect(target(remembered: 12, count: 0), isNull);
      expect(target(remembered: 12, leading: double.nan), isNull);
      expect(target(remembered: 12, maxExtent: double.infinity), isNull);
      expect(target(remembered: 12, maxExtent: -1), isNull);
      expect(target(remembered: null, viewport: double.nan), isNull);
    });
  });

  group('turning a tablet', () {
    testWidgets('upright to sideways: the rail opens on the same row',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      final player = tester.state(find.byType(_Player));

      // Row 12 is first, with its top 20 px cut off.
      lists.page.jumpTo(_listTop + 12 * _row + 20);
      await tester.pump();

      await _turn(tester, _tabletSideways);

      expect(lists.page.hasClients, isFalse);
      expect(lists.pane.offset, 12 * _row);
      expect(lists.carried, ['pane']);
      expect(lists.handoff.pending, isFalse);
      // Child 0 of the Flex is untouched by any of this.
      expect(tester.state(find.byType(_Player)), same(player));
    });

    testWidgets('sideways to upright: the page opens on the same row',
        (tester) async {
      final lists = await _open(tester, _tabletSideways);

      lists.pane.jumpTo(30 * _row + 5);
      await tester.pump();

      await _turn(tester, _tabletUpright);

      expect(lists.pane.hasClients, isFalse);
      expect(lists.page.offset, _listTop + 30 * _row);
      expect(lists.carried, ['page']);
    });

    testWidgets('there and back, twice: the row does not creep',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      lists.page.jumpTo(_listTop + 57 * _row);
      await tester.pump();

      for (var i = 0; i < 2; i++) {
        await _turn(tester, _tabletSideways);
        expect(lists.pane.offset, 57 * _row);
        await _turn(tester, _tabletUpright);
        expect(lists.page.offset, _listTop + 57 * _row);
      }
    });

    testWidgets(
        'the list was not reached upright: the rail shows the playing row',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      lists.page.jumpTo(100);
      await tester.pump();

      await _turn(tester, _tabletSideways);

      // A third of the way down the rail, as when an episode starts.
      expect(lists.pane.offset, closeTo(40 * _row - 776 / 3, 0.01));
      expect(lists.carried, ['pane']);
    });

    testWidgets('...and stays put when the playing row is already in view',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      lists.playing = 2;

      await _turn(tester, _tabletSideways);

      expect(lists.pane.offset, 0);
    });

    testWidgets('a list shorter than the window has nowhere to go',
        (tester) async {
      final lists = await _open(tester, _tabletSideways, rows: 5);

      await _turn(tester, _tabletUpright);
      expect(lists.page.offset, 0);
      await _turn(tester, _tabletSideways);
      expect(lists.pane.offset, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the list changed while it was away: held inside the range',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      lists.page.jumpTo(_listTop + 60 * _row);
      await tester.pump();

      // A filter cut the list to 20 rows in the frame of the turn. Row 60 is
      // gone; the rail is 776 tall and 20 rows are 1360, so it stops at 584.
      lists.rows = 20;
      await _turn(tester, _tabletSideways);

      expect(lists.pane.offset, lists.pane.position.maxScrollExtent);
      expect(lists.pane.offset, 20 * _row - 776);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fullscreen and back, sideways: the rail is where it was',
        (tester) async {
      // Not a turn, but the same swap: the player fills the window, the rail
      // gives way to the page (which gets no height at all), and comes back
      // when fullscreen ends.
      final lists = await _open(tester, _tabletSideways);
      final player = tester.state(find.byType(_Player));
      lists.pane.jumpTo(30 * _row + 5);
      await tester.pump();

      lists.fullscreen.value = true;
      await tester.pump();
      await tester.pump();
      expect(lists.pane.hasClients, isFalse);
      expect(lists.page.position.viewportDimension, 0);
      expect(lists.page.offset, _listTop + 30 * _row);

      lists.fullscreen.value = false;
      await tester.pump();
      await tester.pump();

      expect(lists.pane.offset, 30 * _row);
      expect(tester.state(find.byType(_Player)), same(player));
      expect(tester.takeException(), isNull);
    });

    testWidgets('not showing rows (grid, loading): nothing is carried',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      lists.showingRows = false;
      lists.page.jumpTo(_listTop + 12 * _row);
      await tester.pump();

      await _turn(tester, _tabletSideways);

      expect(lists.pane.offset, 0);
      expect(lists.carried, isEmpty);
      expect(lists.handoff.pending, isFalse);
    });

    testWidgets('opening the page carries nothing', (tester) async {
      for (final size in [_tabletUpright, _tabletSideways]) {
        final lists = await _open(tester, size);
        expect(lists.handoff.pending, isFalse, reason: '$size');
        expect(lists.carried, isEmpty, reason: '$size');
        final open = size == _tabletUpright ? lists.page : lists.pane;
        expect(open.offset, 0, reason: '$size');
      }
    });

    testWidgets('leaving the page leaves a note nobody takes, and no error',
        (tester) async {
      final lists = await _open(tester, _tabletUpright);
      lists.page.jumpTo(_listTop + 12 * _row);
      await tester.pump();

      await tester.pumpWidget(const SizedBox());

      expect(tester.takeException(), isNull);
      expect(lists.carried, isEmpty);
    });
  });

  // The other half of the hand-off. A viewer who was never in the list has no
  // row to keep, and a layout nobody scrolled must not make one up on its way
  // out: upright at the top of the page, a turn there and back (or fullscreen
  // and back, which passes through the rail for a moment) used to come back
  // 550 px down with episode 1 flush under the player.
  group('turning a tablet that was not in the list', () {
    Future<void> fullscreen(WidgetTester tester, _Lists lists, bool on) async {
      lists.fullscreen.value = on;
      await tester.pump();
      await tester.pump();
    }

    testWidgets('upright at the top, sideways and back: still at the top',
        (tester) async {
      final lists =
          await _open(tester, _tabletUpright, playing: 2, pageReveals: true);
      expect(lists.page.offset, 0);
      expect(lists.reveals, 1);

      await _turn(tester, _tabletSideways);
      expect(lists.pane.offset, 0);

      await _turn(tester, _tabletUpright);

      expect(lists.page.offset, 0);
      // Nothing was carried to the page, so it opened its own way: the
      // reveal ran, and did not move because the playing row is in view.
      expect(lists.carried, isNot(contains('page')));
      expect(lists.reveals, 2);
      expect(lists.handoff.pending, isFalse);
    });

    testWidgets('upright at the top, fullscreen and back: still at the top',
        (tester) async {
      // Fullscreen is sideways only, and leaving it shows the rail until the
      // tablet has turned upright again: page -> rail -> page.
      final lists =
          await _open(tester, _tabletUpright, playing: 2, pageReveals: true);

      await fullscreen(tester, lists, true);
      await _turn(tester, _tabletSideways);
      expect(lists.pane.hasClients, isFalse);
      await fullscreen(tester, lists, false);
      expect(lists.pane.offset, 0);
      await _turn(tester, _tabletUpright);

      expect(lists.page.offset, 0);
      expect(lists.carried, isNot(contains('page')));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'the playing row is far down: back upright, the page shows it its '
        'own way', (tester) async {
      final lists =
          await _open(tester, _tabletUpright, playing: 2, pageReveals: true);
      // A later episode started; pressing play leaves the page at its top.
      lists.playing = 40;

      await _turn(tester, _tabletSideways);
      expect(lists.pane.offset, closeTo(40 * _row - 776 / 3, 0.01));

      await _turn(tester, _tabletUpright);

      // Not the rail's first row flush at the top: the playing row a third
      // of the way down, where the page's own reveal puts it.
      expect(lists.carried, ['pane']);
      expect(lists.reveals, 2);
      expect(
        lists.page.offset,
        closeTo(
          _listTop + 40 * _row - lists.page.position.viewportDimension / 3,
          0.01,
        ),
      );
    });

    testWidgets('the rail was scrolled in between: that row is carried',
        (tester) async {
      final lists =
          await _open(tester, _tabletUpright, playing: 2, pageReveals: true);

      await _turn(tester, _tabletSideways);
      lists.pane.jumpTo(30 * _row + 5);
      await tester.pump();
      await _turn(tester, _tabletUpright);

      expect(lists.page.offset, _listTop + 30 * _row);
      expect(lists.carried, ['pane', 'page']);
      // Carried, so the page did not reveal on top of it.
      expect(lists.reveals, 1);
    });

    testWidgets('opened sideways and never scrolled: upright, at the top',
        (tester) async {
      final lists =
          await _open(tester, _tabletSideways, playing: 2, pageReveals: true);

      await _turn(tester, _tabletUpright);

      expect(lists.page.offset, 0);
      expect(lists.carried, isEmpty);
      expect(lists.reveals, 1);
    });

    testWidgets('row 0 is a row like any other: there and back',
        (tester) async {
      final lists =
          await _open(tester, _tabletUpright, playing: 2, pageReveals: true);
      // In the list, on its first row: that is a place, and it is kept.
      lists.page.jumpTo(_listTop + 20);
      await tester.pump();

      await _turn(tester, _tabletSideways);
      expect(lists.pane.offset, 0);
      await _turn(tester, _tabletUpright);

      expect(lists.page.offset, _listTop);
      expect(lists.carried, ['pane', 'page']);
    });

    testWidgets(
        'sideways, fullscreen and back with a rail nobody scrolled: the '
        'rail is where it was', (tester) async {
      final lists =
          await _open(tester, _tabletUpright, playing: 2, pageReveals: true);
      lists.playing = 40;
      await _turn(tester, _tabletSideways);
      final rail = lists.pane.offset;
      expect(rail, closeTo(40 * _row - 776 / 3, 0.01));

      // The page takes the rail's place with no height at all. There is
      // nothing to reveal in it, and a reveal there would be carried back to
      // the rail as if the viewer had scrolled.
      await fullscreen(tester, lists, true);
      expect(lists.page.position.viewportDimension, 0);
      expect(lists.page.offset, 0);
      expect(lists.reveals, 1);

      await fullscreen(tester, lists, false);

      expect(lists.pane.offset, closeTo(rail, 0.01));
      expect(tester.takeException(), isNull);
    });
  });

  // The one hard rule: a phone is a phone however it is held. Sideways it is
  // 832 dp wide, a medium window, and its lists still start where they do
  // today.
  group('turning a phone', () {
    testWidgets('upright to sideways carries nothing', (tester) async {
      final lists = await _open(tester, _phoneUpright);
      lists.page.jumpTo(_listTop + 12 * _row + 20);
      await tester.pump();

      await _turn(tester, _phoneSideways);

      expect(lists.pane.offset, 0);
      expect(lists.carried, isEmpty);
      expect(lists.handoff.pending, isFalse);
    });

    testWidgets('sideways to upright carries nothing', (tester) async {
      final lists = await _open(tester, _phoneSideways);
      lists.pane.jumpTo(30 * _row);
      await tester.pump();

      await _turn(tester, _phoneUpright);

      expect(lists.page.offset, 0);
      expect(lists.carried, isEmpty);
      expect(lists.handoff.pending, isFalse);
    });
  });
}
