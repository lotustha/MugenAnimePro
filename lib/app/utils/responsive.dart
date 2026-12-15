import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Material 3 window size classes.
enum WindowSize { compact, medium, expanded }

/// Layout helpers so grids, padding and content width adapt to tablets instead
/// of each screen inventing its own `width > 600 ? 4 : 2` rule.
extension Responsive on BuildContext {
  Size get _screen => MediaQuery.sizeOf(this);

  double get screenWidth => _screen.width;

  WindowSize get windowSize {
    final w = screenWidth;
    if (w >= 840) return WindowSize.expanded;
    if (w >= 600) return WindowSize.medium;
    return WindowSize.compact;
  }

  /// Deliberately NOT named `isTablet`: GetX's own `ContextExtensionss` puts an
  /// `isTablet` on BuildContext derived from the *device's* shortest side, and
  /// two same-named extension members on one type is an ambiguity error at
  /// every call site that imports both. The distinction is real, too — this one
  /// tracks the current *window*, so it responds to split-screen and foldables.
  bool get isTabletLayout => windowSize != WindowSize.compact;

  /// Whether this is a physically large device, judged on the shortest side so
  /// the answer does not change when the screen rotates.
  ///
  /// [isTabletLayout] tracks the current window and is the right test for grids
  /// and padding, which should reflow when a window resizes. It is the wrong
  /// test for choosing between two structurally different layouts: a phone in
  /// landscape is wide enough to cross the tablet threshold, so a branch on it
  /// swaps one widget subtree for another on rotation and every element
  /// underneath -- a playing WebView included -- is destroyed and rebuilt.
  /// shortestSide does not change when the screen turns, so a branch on this is
  /// decided once per device and stays put.
  bool get isWideDevice => _screen.shortestSide >= 600;

  /// The size class the tablet layouts are chosen by: [windowSize] on a
  /// tablet ([isWideDevice]), and compact on a phone however it is held.
  ///
  /// [windowSize] alone is the wrong gate for them. A phone turned sideways
  /// on the watch page is 832 dp wide, a medium window, and it must keep the
  /// phone layout: two panes, a centred column or a capped sheet in a window
  /// 384 dp tall is a worse phone, not a tablet. Every tablet branch asks
  /// this (or [isTabletUi]), never [isTabletLayout] or a raw width.
  ///
  /// It is medium or expanded on a tablet and never compact: a short side of
  /// 600 means the window is at least 600 wide.
  WindowSize get layoutSize => isWideDevice ? windowSize : WindowSize.compact;

  /// Whether to lay out for a tablet: [layoutSize] is not compact.
  bool get isTabletUi => layoutSize != WindowSize.compact;

  /// Caps body width on large screens so cards and text don't stretch across a
  /// whole tablet. Phones are unaffected.
  double get maxContentWidth => isTabletLayout ? 1200 : double.infinity;

  /// Width actually available to content, after the [maxContentWidth] cap.
  double get contentWidth => math.min(screenWidth, maxContentWidth);

  EdgeInsets get pagePadding => EdgeInsets.symmetric(
        horizontal: switch (windowSize) {
          WindowSize.compact => 12,
          WindowSize.medium => 20,
          WindowSize.expanded => 28,
        },
      );

  double get gridSpacing => isTabletLayout ? 10 : 4;

  /// Column count derived from a target tile width, so tiles stay a sensible
  /// size on every screen instead of growing with the display.
  ///
  /// [targetTileWidth] is tuned per grid to preserve the existing phone layout:
  /// pass the width a tile has on a phone today. [minColumns] guarantees small
  /// or split-screen windows never collapse below the phone layout.
  int gridColumns({required double targetTileWidth, int minColumns = 2}) =>
      gridColumnsForWidth(
        contentWidth,
        targetTileWidth: targetTileWidth,
        minColumns: minColumns,
      );

  /// Pixel width to decode an image at, for a tile of [logicalWidth].
  ///
  /// Posters are served far larger than the tiles they're drawn into; decoding
  /// them full-size is the main source of grid scroll jank and memory churn.
  int cacheWidthFor(double logicalWidth) =>
      (logicalWidth * MediaQuery.devicePixelRatioOf(this)).round();

  // ── Home-page shelves ──────────────────────────────────────────────────────
  //
  // The home page is horizontal "shelves" of poster cards. Every dimension used
  // to be hard-coded at the phone value, so on a tablet the page rendered as
  // phone-sized cards adrift in a very wide row. These derive from the window
  // size class instead; the compact values are exactly the old constants, so
  // phones are pixel-identical.

  /// Width of one poster card in a home-page shelf.
  double get posterCardWidth => switch (windowSize) {
        WindowSize.compact => 180,
        WindowSize.medium => 200,
        WindowSize.expanded => 220,
      };

  /// Gap between poster cards in a shelf.
  double get posterCardGap => isTabletLayout ? 24 : 20;

  /// Height of the hero carousel.
  ///
  /// Capped against the window's own height, not just its width. A phone in
  /// landscape is a *medium* window but only ~384dp tall: 260 of hero plus the
  /// app bar and the category row came to more than the screen, so the carousel
  /// was cut off at the bottom. Half the available height is the ceiling.
  double get heroCarouselHeight {
    final byWidth = switch (windowSize) {
      WindowSize.compact => 200.0,
      WindowSize.medium => 260.0,
      WindowSize.expanded => 320.0,
    };
    // Never zero: the window can report a 0x0 size on a cold start from a
    // notification or a process restore, and a zero-height carousel is a
    // zero-extent viewport -- see [canLayoutCarousel].
    return math.max(120.0, math.min(byWidth, _screen.height * 0.5));
  }

  /// Fraction of the viewport one hero slide occupies.
  ///
  /// Phones are judged by device, not window: turning a phone sideways makes it
  /// a *medium* window, so the landscape rule below was keyed to a size class a
  /// phone could never be in while landscape. The 0.4 branch was dead code and
  /// a sideways phone got 0.62 -- one slide most of the way across a 832dp
  /// screen. Tablets need a smaller fraction, not a larger one: 0.8 of a 1200dp
  /// body would be a single 960dp slide, so the shelf would show one item and
  /// no peek.
  double heroViewportFraction(Orientation orientation) {
    if (!isWideDevice) {
      return orientation == Orientation.portrait ? 0.8 : 0.4;
    }
    return windowSize == WindowSize.expanded ? 0.55 : 0.62;
  }
}

/// Aspect ratio of a poster card's artwork (width / height).
///
/// Every home-page poster was authored at 180x255; keeping the ratio in one
/// place is what lets the card width drive the height on larger windows.
const double kPosterAspectRatio = 180 / 255;

/// Poster artwork height for a card of [cardWidth].
double posterHeightFor(double cardWidth) => cardWidth / kPosterAspectRatio;

/// Column count for [width], for call sites that already have a width but no
/// BuildContext. See [Responsive.gridColumns].
int gridColumnsForWidth(
  double width, {
  required double targetTileWidth,
  int minColumns = 2,
}) {
  assert(targetTileWidth > 0);
  return math.max(minColumns, (width / targetTileWidth).floor());
}

/// Centres and width-caps [child] on tablets. No-op on phones.
class ContentWidthLimit extends StatelessWidget {
  final Widget child;
  const ContentWidthLimit({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!context.isTabletLayout) return child;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: context.maxContentWidth),
        child: child,
      ),
    );
  }
}

/// Whether a horizontal PageView/carousel can be laid out in [constraints].
///
/// `RenderSliverFillViewport.itemExtent` is `viewportMainAxisExtent *
/// viewportFraction`, and the first thing layout does with it is
/// `scrollOffset ~/ itemExtent`. With a zero or unbounded width that is
/// `x ~/ 0` -- "Unsupported operation: Infinity or NaN toInt", thrown from
/// inside the render tree where no widget can catch it. It came from the home
/// hero carousel whenever the app was laid out with no window metrics yet
/// (cold start from a notification, a process restore, a fold/split-screen
/// resize): 561 fatals a week across four Crashlytics groups. The caller
/// renders a spacer instead until a real width arrives.
bool canLayoutCarousel(BoxConstraints constraints) =>
    canLayoutViewport(constraints, Axis.horizontal);

/// Whether a scrollable scrolling along [axis] can be laid out in [constraints].
///
/// The general form of [canLayoutCarousel]. A viewport given a zero or
/// unbounded extent along its own scroll axis computes a non-finite scroll
/// offset, and `RenderViewport.performLayout` hands that to
/// `getMinChildIndexForScrollOffset`, where `scrollOffset ~/ itemExtent`
/// throws "Unsupported operation: Infinity or NaN toInt" from inside the
/// render tree, where no widget can catch it. Worse, the offset does not
/// recover: `applyContentDimensions` clamps `pixels` against NaN and keeps it
/// there, so the screen throws again on the very next frame and every frame
/// after -- the Crashlytics events arrive every ~30ms.
///
/// Debug builds never show this. The unbounded-constraints assertion inside
/// `RenderFlex` fires first and names the real problem; in release that
/// assertion is compiled out and an `Expanded` under an unbounded main axis
/// quietly hands its child `Infinity`.
bool canLayoutViewport(BoxConstraints constraints, Axis axis) {
  final extent =
      axis == Axis.horizontal ? constraints.maxWidth : constraints.maxHeight;
  return extent.isFinite && extent > 0;
}
