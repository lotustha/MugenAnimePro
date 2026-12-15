import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/widgets.dart';
import 'package:suraj_anime/app/utils/responsive.dart';

/// The offset to react to when a [ScrollController] may be attached to more
/// than one scroll view — or to none.
///
/// `ScrollController.offset` reads `positions.single`, so it throws
/// `Bad state: Too many elements` the moment two views share one controller.
/// That is not a hypothetical here: the anime-detail route is bound with
/// `fenix: true`, so opening a title from another title's "recommended" row
/// hands the second page the *same* `AnimeDetailController` — and therefore
/// the same `ScrollController` — while the first page is still mounted
/// underneath. Every scroll on the new page then threw out of the listener
/// (581 fatals a week, 55 users), and the app-bar tint stopped updating.
///
/// `positions.last` is the most recently attached view: the one on top, which
/// is the one the user is scrolling. Null means nothing is attached yet, and
/// the caller should do nothing rather than assume zero.
double? visibleScrollOffset(ScrollController controller) {
  final positions = controller.positions;
  if (positions.isEmpty) return null;
  return positions.last.pixels;
}

/// The offset an episode pane should scroll to so the row at [index] is
/// visible, or null when it should not scroll at all.
///
/// Returns null rather than a number whenever the measurement it was given is
/// not usable. That is the whole point of the function: a `ScrollPosition` can
/// report a NaN or infinite `viewportDimension` for a frame — a pane laid out
/// before the window has metrics, or during the route transition that starts
/// an episode — and `(index * rowHeight - viewport / 3).clamp(...)` propagates
/// that straight into `jumpTo`. Nothing downstream catches it: the next layout
/// pass computes `scrollOffset ~/ itemExtent` for the fixed-extent list and
/// throws "Unsupported operation: Infinity or NaN toInt" from inside
/// `performLayout`, where no widget can catch it, on every frame from then on.
/// 319 fatals across 30 users on 14.10.07.
///
/// [maxExtent] must be a real range for the same reason `clamp` demands it:
/// `clamp(0.0, -1)` throws.
double? paneScrollTarget({
  required int index,
  required double rowHeight,
  required double viewport,
  required double maxExtent,
  required double pixels,
}) {
  if (!viewport.isFinite ||
      !maxExtent.isFinite ||
      !pixels.isFinite ||
      !rowHeight.isFinite) {
    return null;
  }
  if (maxExtent < 0) return null;

  final top = index * rowHeight;
  // Already comfortably in view: moving would be motion for its own sake.
  if (top >= pixels && top + rowHeight <= pixels + viewport) return null;

  // Land the row a third of the way down rather than flush at the top, so the
  // episodes either side of it are visible too.
  return (top - viewport / 3).clamp(0.0, maxExtent);
}

/// [paneScrollTarget] for a list that starts [listTop] px down a longer scroll
/// view — the upright watch page, where the now-playing block, servers and
/// action card sit above the episode rows in one CustomScrollView.
///
/// The in-view test and every finiteness guard are [paneScrollTarget]'s, run
/// in the list's own coordinates. The target itself is computed in page
/// coordinates: the pane's lower clamp at 0 would otherwise stop a row near
/// the top of the list from landing a third of the way down the viewport.
double? listScrollTarget({
  required double listTop,
  required int index,
  required double rowHeight,
  required double viewport,
  required double maxExtent,
  required double pixels,
}) {
  if (!listTop.isFinite) return null;
  final pane = paneScrollTarget(
    index: index,
    rowHeight: rowHeight,
    viewport: viewport,
    maxExtent: maxExtent,
    pixels: pixels - listTop,
  );
  if (pane == null) return null;
  return (listTop + index * rowHeight - viewport / 3).clamp(0.0, maxExtent);
}

/// Whether the upright watch page should bring the playing episode into view
/// now: once per page ([revealed] false), with the rows on screen, something
/// playing, and the episode's servers in ([infoReady]).
///
/// [infoReady] matters because the server pills and the action card are
/// inserted above the list only when the servers answer -- 250 to 340 px of
/// content. Revealing before that measures a list top that is about to move,
/// and leaves the row near the bottom edge or off screen.
bool shouldRevealPlaying({
  required bool revealed,
  required bool loading,
  required bool hasEpisodes,
  required bool gridMode,
  required bool hasCurrent,
  required bool infoReady,
}) =>
    !revealed &&
    !loading &&
    hasEpisodes &&
    !gridMode &&
    hasCurrent &&
    infoReady;

// ── The episode list, handed from one layout to the other ───────────────────
//
// The watch page shows the episode list in one of two scroll views: upright,
// the page's own (the now-playing block, servers and action card above the
// rows), and sideways the rail's (only the rows). They sit at the same place
// in the tree and are swapped when the window turns, so each used to open at
// the top and turning a tablet threw away where the viewer was in the list.
// Everything below carries one number across the swap: the row that was first.

/// How far short of a row boundary an offset may be and still count as on it.
///
/// A hundredth of a logical pixel: nothing anyone can see, and far more than
/// the rounding error it is here for (see [firstVisibleEpisodeIndex]).
const double _kRowBoundarySlack = 0.01;

/// The index of the row at the top edge of a list of [count] rows, each
/// [rowHeight] tall, that starts [leadingExtent] px down a scroll view now
/// scrolled to [offset].
///
/// Null when the list has not been reached ([offset] is above its first
/// row): there is no first row to speak of, and the caller shows the playing
/// episode instead. Null too when there are no rows or a measurement is not a
/// usable number, for the reason [paneScrollTarget] gives.
///
/// The slack is for the round trip. A hand-off jumps to
/// `leadingExtent + index * rowHeight`, and the next one reads the index back
/// out of that offset; with a list top like 612.33 the subtraction can come
/// back a rounding error short of the boundary. Floored as it stands that is
/// the row before, and the list would creep up a row on every turn.
int? firstVisibleEpisodeIndex({
  required double offset,
  required double leadingExtent,
  required double rowHeight,
  required int count,
}) {
  if (!offset.isFinite || !leadingExtent.isFinite || !rowHeight.isFinite) {
    return null;
  }
  if (rowHeight <= 0 || count <= 0) return null;
  final into = offset - leadingExtent + _kRowBoundarySlack;
  if (into < 0) return null;
  return math.min((into / rowHeight).floor(), count - 1);
}

/// Where the list layout that has just replaced the other should jump to, or
/// null when it should stay where it is.
///
/// [remembered] is the row that was first in the layout that left
/// ([firstVisibleEpisodeIndex]). It goes back to the top edge, which is where
/// it was. When it is null the viewer had no place in the list (it had not
/// been reached, or nobody had scrolled it: see [EpisodeListHandoff]), so
/// there is none to keep; the [playing] row is shown instead, by
/// [listScrollTarget]'s rules (a third of the way down, and no movement when
/// it is already in view). [playing] is -1 when nothing is.
///
/// [leadingExtent] is where the rows start in the arriving scroll view: 0 for
/// the rail, the measured list top for the page.
double? handoffScrollTarget({
  required int? remembered,
  required int playing,
  required int count,
  required double leadingExtent,
  required double rowHeight,
  required double viewport,
  required double maxExtent,
  required double pixels,
}) {
  if (count <= 0) return null;
  if (remembered == null) {
    if (playing < 0 || playing >= count) return null;
    return listScrollTarget(
      listTop: leadingExtent,
      index: playing,
      rowHeight: rowHeight,
      viewport: viewport,
      maxExtent: maxExtent,
      pixels: pixels,
    );
  }
  if (!leadingExtent.isFinite || !rowHeight.isFinite || !maxExtent.isFinite) {
    return null;
  }
  if (maxExtent < 0) return null;
  // The list can have changed between the two layouts (a filter, a season):
  // a row it no longer has becomes its last one.
  final row = math.max(0, math.min(remembered, count - 1));
  return (leadingExtent + row * rowHeight).clamp(0.0, maxExtent);
}

/// How far down its scroll view the sliver holding [context] ends: the scroll
/// extent of every sliver before it, plus its own. With [context] in the last
/// sliver above a list, that is where the list starts.
///
/// Read from the slivers' own layout rather than from where a box is on
/// screen, for two reasons. It does not depend on how far the view is
/// scrolled, so it is right even when the sliver is far above the viewport.
/// And it can be read while the scroll view is leaving the tree, which is
/// when the watch page needs it: a render object that has been detached
/// cannot be asked for its position (`getTransformTo` asserts it is
/// attached), but it still holds the constraints and geometry of its last
/// layout, which is the layout the viewer was looking at.
///
/// Null when there is nothing to read: no context, no sliver above it, or a
/// sliver that has not been laid out.
double? scrollExtentThrough(BuildContext? context) {
  if (context == null || !context.mounted) return null;
  RenderObject? node = context.findRenderObject();
  while (node != null && node is! RenderSliver) {
    node = node.parent;
  }
  if (node is! RenderSliver) return null;
  final geometry = node.geometry;
  // No geometry means no layout yet, and then no constraints either.
  if (geometry == null) return null;
  final end = node.constraints.precedingScrollExtent + geometry.scrollExtent;
  return end.isFinite ? end : null;
}

/// The note one episode-list layout leaves for the other when the watch page
/// swaps them: which row was first.
///
/// Owned by the page's controller, which outlives both layouts. The layout
/// going out of the tree calls [leave]; the one that replaced it calls
/// [arrive] once it has been laid out. A note is taken once. Nothing is left
/// when the list was not showing rows, and then the arriving layout opens as
/// it always has.
///
/// The row on the note is null when the viewer had no place in the list. That
/// is the upright page scrolled short of its rows, and it is also any layout
/// that opened without being given a row and has not moved since: nobody
/// chose where it is, so its first row is not a place to keep. Without the
/// second half a round trip makes a place out of nothing. Fullscreen on an
/// upright tablet ends page -> rail -> page (the rail shows until the tablet
/// has turned back), and the rail, whose list starts at 0, would hand the page
/// "row 0": the page came back 550 px down, the now-playing block and the
/// servers above the fold, when it had been at its top.
class EpisodeListHandoff {
  EpisodeListHandoff({
    required this.rowHeight,
    required this.rowCount,
    required this.playingRow,
  });

  final double rowHeight;

  /// How many rows the list is showing now. 0 when it is not showing rows at
  /// all (still loading, or the grid of numbers, which has several episodes
  /// to a row and none of this arithmetic).
  final int Function() rowCount;

  /// The playing episode's index in the list, -1 when it is not in it.
  final int Function() playingRow;

  bool _pending = false;
  int? _row;

  /// The scroll view that opened without being given a row, and the offset it
  /// was left at then. While it is still exactly there it has no place in the
  /// list to hand on.
  ScrollController? _unplaced;
  double _unplacedAt = 0;

  /// Whether a layout has left a note that no layout has taken yet.
  bool get pending => _pending;

  void _markUnplaced(ScrollController scroll) {
    _unplaced = null;
    if (!scroll.hasClients) return;
    final position = scroll.positions.last;
    if (!position.hasPixels) return;
    _unplaced = scroll;
    _unplacedAt = position.pixels;
  }

  /// Tells the note that the list on [scroll] has just opened with no note to
  /// take (the page was opened this way up). Called once it has been laid out.
  void opened(ScrollController scroll) => _markUnplaced(scroll);

  /// Records the first visible row of the list on [scroll], which starts
  /// [leadingExtent] px down it. The row is null when the list has not been
  /// reached, or when [scroll] opened without a row and has not moved since.
  /// Replaces any note still there.
  ///
  /// Safe to call from `deactivate`: it reads the scroll position, which is
  /// still attached then, and nothing that needs a render object.
  void leave(ScrollController scroll, {required double? leadingExtent}) {
    final unplaced = _unplaced;
    final unplacedAt = _unplacedAt;
    _pending = false;
    _row = null;
    _unplaced = null;
    final count = rowCount();
    if (count <= 0 || leadingExtent == null || !scroll.hasClients) return;
    // positions.last, not .position: see visibleScrollOffset.
    final position = scroll.positions.last;
    if (!position.hasPixels) return;
    final untouched =
        identical(unplaced, scroll) && position.pixels == unplacedAt;
    _row = untouched
        ? null
        : firstVisibleEpisodeIndex(
            offset: position.pixels,
            leadingExtent: leadingExtent,
            rowHeight: rowHeight,
            count: count,
          );
    _pending = true;
  }

  /// Takes the note, if there is one, and puts the list on [scroll] where it
  /// says ([handoffScrollTarget]). A jump, not an animation: the list did not
  /// move, the window did.
  ///
  /// True when a note was applied, even if the list was already in the right
  /// place: the caller must not then scroll to the playing episode itself.
  /// False when there was no note, or it could not be used (no rows, nothing
  /// laid out to measure), and the caller carries on as if none was left.
  ///
  /// [revealsPlayingItself] is for a layout that brings the playing episode
  /// into view its own way when it opens (the upright page: animated, and
  /// only once the servers above the list are in). A note with no row is
  /// then left to it: nothing moves here and the answer is false. The one
  /// exception is a layout with no height, which is left where it is and
  /// answers true.
  bool arrive(
    ScrollController scroll, {
    required double? leadingExtent,
    bool revealsPlayingItself = false,
  }) {
    if (!_pending) return false;
    final remembered = _row;
    _pending = false;
    _row = null;
    // Whatever happens below, short of being put on a remembered row, this
    // layout has opened without a place in the list.
    _markUnplaced(scroll);
    final count = rowCount();
    if (count <= 0 || leadingExtent == null || !scroll.hasClients) return false;
    final position = scroll.positions.last;
    if (!position.hasPixels ||
        !position.hasContentDimensions ||
        !position.hasViewportDimension) {
      return false;
    }
    if (remembered == null) {
      // No height: the player is fullscreen and this layout is only holding
      // the rail's place. There is nothing to show the playing episode in,
      // and scrolling to it here (this way or the caller's) would be carried
      // back to the rail as if the viewer had done it. True, so the caller
      // does not scroll either.
      if (position.viewportDimension <= 0) return true;
      if (revealsPlayingItself) return false;
    }
    final target = handoffScrollTarget(
      remembered: remembered,
      playing: playingRow(),
      count: count,
      leadingExtent: leadingExtent,
      rowHeight: rowHeight,
      viewport: position.viewportDimension,
      maxExtent: position.maxScrollExtent,
      pixels: position.pixels,
    );
    if (target != null) position.jumpTo(target);
    // After the jump: with no row this is where the list was left, and with
    // one it now has a place.
    if (remembered == null) {
      _markUnplaced(scroll);
    } else {
      _unplaced = null;
    }
    return true;
  }
}

/// What the watch page's two episode-list layouts do alike for the hand-off:
/// leave a note on the way out of the tree, take one on the way in.
///
/// Tablets only ([Responsive.isTabletUi]). A phone turned sideways gets the
/// rail too, but phones are to behave exactly as they did: on a phone no note
/// is ever left, so [EpisodeListHandoff.arrive] finds nothing and each layout
/// opens the way it always has.
///
/// A mixin, and here rather than in the view, because the watch page hosts a
/// platform video view and cannot be pumped in a widget test. This can:
/// `test/watch_rotation_handoff_test.dart` turns a stand-in page built on it.
mixin EpisodeListHandoffState<T extends StatefulWidget> on State<T> {
  /// The note both layouts share (the controller's).
  EpisodeListHandoff get listHandoff;

  /// The scroll controller this layout's list is on.
  ScrollController get listScroll;

  /// Where the rows start in this layout's scroll view, or null when that
  /// cannot be measured. Must be readable from `deactivate`: see
  /// [scrollExtentThrough].
  double? get listLeadingExtent;

  /// True for a layout that brings the playing episode into view its own way
  /// when it opens. With no row to carry the hand-off then leaves it alone:
  /// see [EpisodeListHandoff.arrive].
  bool get revealsPlayingItself => false;

  /// Called after a position was carried into this layout.
  void onListCarried() {}

  bool _tabletUi = false;

  @override
  void initState() {
    super.initState();
    // After the first frame: the target is held to the scroll range, and
    // there is no range until the list has been laid out. Asked for
    // unconditionally and decided inside, so this does not depend on the
    // layout going out having been deactivated before this one was created.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // No note is the usual case (the page was just opened; any phone), and
      // then nothing is measured. On a tablet the note is told this list
      // opened without a row, so it has none to hand on until it is scrolled.
      if (!listHandoff.pending) {
        if (_tabletUi) listHandoff.opened(listScroll);
        return;
      }
      final carried = listHandoff.arrive(
        listScroll,
        leadingExtent: listLeadingExtent,
        revealsPlayingItself: revealsPlayingItself,
      );
      if (carried) onListCarried();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Kept here because `deactivate` is too late to ask the context.
    _tabletUi = context.isTabletUi;
  }

  @override
  void deactivate() {
    // Before super, while the scroll view below is still whole. This also
    // runs when the page is closed; that note is never taken and goes with
    // the controller.
    if (_tabletUi) {
      listHandoff.leave(listScroll, leadingExtent: listLeadingExtent);
    }
    super.deactivate();
  }
}
