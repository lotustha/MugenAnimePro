import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

// The pieces the tablet layouts are built from. Each page opts in by asking
// `context.layoutSize` / `context.isTabletUi` (responsive.dart), which are
// compact / false on every phone, a phone turned sideways included, so
// nothing here reaches a phone.

/// Widest a form, a settings list or reading text gets on a tablet: about 75
/// characters of body text, which is as long as a line reads comfortably.
const double kColumnMaxWidth = 640;

/// Widest a list of rows with thumbnails gets on a tablet.
const double kListColumnMaxWidth = 720;

/// Widest a bottom sheet gets on a tablet (Material's own cap is 640). Also
/// the cap of the bars that sit at an edge like one: the notice bar and the
/// pushed in-app message.
const double kTabletSheetMaxWidth = 560;

/// Widest a dialog gets on a tablet.
const double kTabletDialogMaxWidth = 480;

/// Material's own floor for a dialog. A theme that sets a dialog's
/// constraints replaces Material's, so the floor is repeated beside our cap.
const double _kDialogMinWidth = 280;

/// A centred column at most [maxWidth] wide, from the top: forms, settings,
/// lists of rows, reading text. On a phone it is [child] itself.
///
/// It goes INSIDE the scroll view, never around it: around the content of a
/// `SingleChildScrollView`, or around each row a list builds. A scroll view
/// wrapped in it would be [maxWidth] wide too, and a drag that starts in the
/// margin beside it, where the thumbs rest on a tablet held sideways, would
/// scroll nothing. Inside, the scroll view keeps the width of the page and
/// scrolls from anywhere on it, as it does on a phone. A lazy list that
/// would rather pad itself than wrap every row uses [columnInset].
///
/// The child fills the column, as it fills the screen on a phone, so rows
/// and captions start at the column's edge rather than wherever their own
/// width would centre them. In a pane narrower than [maxWidth] the column is
/// the pane. Its height is the child's.
class CenteredColumn extends StatelessWidget {
  const CenteredColumn({
    super.key,
    this.maxWidth = kColumnMaxWidth,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.isTabletUi) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// The side padding of a list that keeps the full width of its pane while
/// its rows sit in the centred column: the page gutter on a phone, and on a
/// tablet whatever centres a column [maxWidth] wide in [available], never
/// less than the gutter.
///
/// For a lazy list (`ListView.builder`, a sliver's padding), in place of its
/// gutter: `padding: EdgeInsets.symmetric(horizontal: columnInset(c, w))`.
/// The list still spans the pane, so it scrolls from the margins too (see
/// [CenteredColumn]). The rows are the column: at most [maxWidth] wide, with
/// no gutter to add inside.
///
/// [available] is the width the list is given (a `LayoutBuilder`'s, not the
/// window's: inside the shell the pane is narrower by the rail).
double columnInset(
  BuildContext c,
  double available, {
  double maxWidth = kColumnMaxWidth,
}) {
  final gutter = pageGutter(c);
  // A list can be asked before the window has a size (see guardZeroWindow).
  if (!c.isTabletUi || !available.isFinite) return gutter;
  return math.max(gutter, (available - maxWidth) / 2);
}

/// Two panes side by side with a hairline between: [start] exactly
/// [startWidth] wide, [end] the rest.
///
/// Each pane is as tall as the space given, so each scrolls on its own: hand
/// it scrollables, and a short window (split screen, the keyboard) scrolls
/// instead of overflowing. It needs a bounded height: use it as a page body,
/// not inside a scroll view.
///
/// It does not choose a breakpoint. The caller decides when two panes fit
/// (`context.isTabletUi`, `context.layoutSize`) and builds its phone layout
/// otherwise, around the same controllers, so turning the device keeps the
/// page's state.
class TwoPane extends StatelessWidget {
  const TwoPane({
    super.key,
    required this.start,
    required this.end,
    required this.startWidth,
    this.gap = 24,
  });

  final Widget start;
  final Widget end;
  final double startWidth;

  /// Space between the hairline and [end]. [start] brings its own padding.
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: startWidth, child: start),
        const ColoredBox(color: AppColors.border, child: SizedBox(width: 1)),
        SizedBox(width: gap),
        Expanded(child: end),
      ],
    );
  }
}

/// Columns for a grid [width] wide: the smallest count, never under [min],
/// whose tiles are at most [maxTile] wide with [gap] between them.
///
/// So a wider grid gains columns instead of bigger tiles. [width] is what
/// the tiles share: the width the grid is given (a `LayoutBuilder`'s, not
/// the window's: inside the shell the pane is narrower by the rail) less the
/// grid's own side padding.
int columnsForWidth(
  double width, {
  required double maxTile,
  required double gap,
  required int min,
}) {
  assert(maxTile > 0 && gap >= 0 && min >= 1);
  // A grid can be asked before the window has a size (see guardZeroWindow).
  if (!width.isFinite || width <= 0) return min;
  // n tiles and n - 1 gaps fill the width, so the tile is at most maxTile
  // when n >= (width + gap) / (maxTile + gap). The epsilon keeps a width
  // that lands exactly on a count from being rounded up past it.
  final count = ((width + gap) / (maxTile + gap) - 1e-9).ceil();
  return math.max(min, count);
}

/// The app's builder on a tablet: every bottom sheet is at most
/// [kTabletSheetMaxWidth] wide and every dialog at most
/// [kTabletDialogMaxWidth], centred.
///
/// One theme override above the navigator, so the sheets and dialogs that do
/// not go through `AppSheet` (raw `showModalBottomSheet`, `Get.bottomSheet`,
/// `AlertDialog`, `Get.dialog`) are covered without touching each call. A
/// sheet or dialog that passes constraints of its own keeps them.
///
/// Judged by the device ([Responsive.isWideDevice]), so the answer does not
/// change when the tablet is turned and an open sheet stays open. On a
/// phone, turned sideways too, [child] is returned as it came: a phone keeps
/// today's widths.
Widget tabletSurfaces(BuildContext context, Widget? child) {
  final page = child ?? const SizedBox.shrink();
  if (!context.isWideDevice) return page;
  final theme = Theme.of(context);
  return Theme(
    data: theme.copyWith(
      bottomSheetTheme: theme.bottomSheetTheme.copyWith(
        constraints: const BoxConstraints(maxWidth: kTabletSheetMaxWidth),
      ),
      dialogTheme: theme.dialogTheme.copyWith(
        constraints: const BoxConstraints(
          minWidth: _kDialogMinWidth,
          maxWidth: kTabletDialogMaxWidth,
        ),
      ),
    ),
    child: page,
  );
}
