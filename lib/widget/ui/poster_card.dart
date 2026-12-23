import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

const double kPosterGap = 8;

/// Space under a poster for its one-line title.
const double kPosterCaptionHeight = 28;

/// Width / height of a poster in a grid.
const double kPosterAspect = 0.70;

/// Widest a poster tile gets in a grid on a tablet: a wider grid gains
/// columns instead (see [columnsForWidth]).
const double kTabletPosterMaxTile = 150;

/// Fewest columns a poster grid has on a tablet, however narrow its pane.
const int _kTabletPosterMinColumns = 4;

/// Poster size for rows. On a tablet 132x188, so a row shows more titles
/// instead of larger ones. On a phone by its window, as before the tablet
/// layouts: 112x160, and 140x200 or 160x228 when it is turned sideways.
Size posterSize(BuildContext context) {
  if (context.isTabletUi) return const Size(132, 188);
  return switch (context.windowSize) {
    WindowSize.compact => const Size(112, 160),
    WindowSize.medium => const Size(140, 200),
    WindowSize.expanded => const Size(160, 228),
  };
}

/// Poster grid columns by the window: compact 3, medium 4, expanded 6.
///
/// What a phone's grids use, upright and sideways. On a tablet [PosterGrid]
/// and [posterGridView] count from the width they are given instead.
int posterGridColumns(BuildContext context) => switch (context.windowSize) {
      WindowSize.compact => 3,
      WindowSize.medium => 4,
      WindowSize.expanded => 6,
    };

/// Columns of a poster grid whose tiles share [contentWidth]: the grid's own
/// width less its side padding.
///
/// On a tablet the count comes from that width, not the window: inside the
/// shell the pane is narrower than the window by the rail, and a count taken
/// from the window made tiles of a different size on every page.
int _posterColumns(BuildContext context, double contentWidth) =>
    context.isTabletUi
        ? columnsForWidth(
            contentWidth,
            maxTile: kTabletPosterMaxTile,
            gap: kPosterGap,
            min: _kTabletPosterMinColumns,
          )
        : posterGridColumns(context);

/// A poster grid's padding when the caller gives none: the page gutter at
/// the sides on a tablet, 16 on a phone however it is held.
EdgeInsets _posterGridPadding(BuildContext context) {
  final side = context.isTabletUi ? kPageGutterTablet : kPageGutter;
  return EdgeInsets.fromLTRB(side, 8, side, 16);
}

/// A poster from the image cache, decoded no larger than [width] x [height]
/// pixels: its shape is kept and it is never enlarged.
///
/// The bound is applied when the file is decoded, not by the disk cache.
/// `CachedNetworkImageProvider(url, maxWidth: ...)` looks the same but makes
/// the cache manager decode the poster, re-encode it as a PNG at that size and
/// keep it as a second file, one per slot size, in a cache that holds 200
/// files for the whole app.
ImageProvider posterImage(String url, {int? width, int? height}) => ResizeImage(
      CachedNetworkImageProvider(url),
      width: width,
      height: height,
      policy: ResizeImagePolicy.fit,
    );

/// One poster: art (radius 6, `surface` behind), optional badge bottom-left,
/// optional overlay, one-line title below. With [width]/[height] the art has
/// that size; without, it is 0.70 aspect and fills the available width.
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.onTap,
    this.width,
    this.height,
    this.badge,
    this.overlay,
    this.onLongPress,
  });

  final String imageUrl;
  final String title;
  final VoidCallback onTap;
  final double? width;
  final double? height;
  final Widget? badge;
  final Widget? overlay;
  final VoidCallback? onLongPress;

  Widget _art(double slotWidth, bool kiro) {
    // Same ~2.2x-of-slot caps as LatestEpisodeContainer, scaled to this slot.
    final scale = slotWidth / 180;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
              color: kiro ? KiroTokens.surfaceContainer : AppColors.surface),
          if (imageUrl.isNotEmpty)
            Image(
              image: posterImage(
                imageUrl,
                width: (400 * scale).round(),
                height: (570 * scale).round(),
              ),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          if (overlay != null) overlay!,
          // The redesign: the badge top-left, a hairline border over the art.
          if (badge != null)
            kiro
                ? Positioned(left: 4, top: 4, child: badge!)
                : Positioned(left: 6, bottom: 6, child: badge!),
          if (kiro)
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: KiroTokens.borderSm,
                  border: Border.fromBorderSide(
                      BorderSide(color: KiroTokens.outlineVariant)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = width;
    final h = height;
    final kiro = KiroScope.of(context);
    final Widget art;
    if (w != null && h != null) {
      art = SizedBox(width: w, height: h, child: _art(w, kiro));
    } else {
      art = LayoutBuilder(
        builder: (context, c) => AspectRatio(
          aspectRatio: kPosterAspect,
          child: _art(c.maxWidth.isFinite ? c.maxWidth : 180, kiro),
        ),
      );
    }
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        art,
        // The redesign's title-md caption: 4 + 20 still fits the 28 kept
        // under a poster.
        SizedBox(height: kiro ? KiroTokens.gutterXs : 6),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: kiro ? KiroText.titleMd : kCaptionStyle,
        ),
      ],
    );
    return SizedBox(
      width: w,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: column,
      ),
    );
  }
}

SliverGridDelegate _gridDelegate(
  BuildContext context,
  double width,
  EdgeInsets padding,
) {
  final content = width - padding.horizontal;
  final cols = _posterColumns(context, content);
  // Never negative: a pane narrower than its own padding and gaps (a window
  // still being sized) would otherwise ask for a negative row height.
  final tile = math.max(0.0, content - kPosterGap * (cols - 1)) / cols;
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: cols,
    crossAxisSpacing: kPosterGap,
    mainAxisSpacing: 16,
    mainAxisExtent: tile / kPosterAspect + kPosterCaptionHeight,
  );
}

/// [_gridDelegate] for a grid that is not told its width: the tile comes from
/// the sliver's own cross-axis extent, which already excludes the padding.
///
/// [columns] is the count on a phone; null on a tablet, where it is counted
/// from that same extent (see [_posterColumns]).
class _PosterGridDelegate extends SliverGridDelegate {
  const _PosterGridDelegate(this.columns);

  final int? columns;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final columns = this.columns ??
        columnsForWidth(
          constraints.crossAxisExtent,
          maxTile: kTabletPosterMaxTile,
          gap: kPosterGap,
          min: _kTabletPosterMinColumns,
        );
    final tile = math.max(
            0.0, constraints.crossAxisExtent - kPosterGap * (columns - 1)) /
        columns;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: kPosterGap,
      mainAxisSpacing: 16,
      mainAxisExtent: tile / kPosterAspect + kPosterCaptionHeight,
    ).getLayout(constraints);
  }

  @override
  bool shouldRelayout(_PosterGridDelegate oldDelegate) =>
      oldDelegate.columns != columns;
}

/// [PosterGrid] as a real [GridView], to be the child of a `SmartRefresher`.
///
/// The refresher only merges a child that is a `ScrollView` into its own
/// scroll view: header, these tiles and footer in one viewport, tiles built
/// as they come near the screen. Any other child, [PosterGrid] included, is
/// laid out as one box 1,111,111 px tall, which builds every item.
///
/// No physics and no controller on purpose: the refresher would adopt them,
/// and bouncing physics takes the clamp off its over-scroll.
GridView posterGridView(
  BuildContext context, {
  required List<SmallAnimeDetail> items,
  required void Function(SmallAnimeDetail) onTap,
  bool showBadges = false,
  EdgeInsets? padding,
}) {
  return GridView.builder(
    padding: padding ?? _posterGridPadding(context),
    gridDelegate: _PosterGridDelegate(
        context.isTabletUi ? null : posterGridColumns(context)),
    itemCount: items.length,
    itemBuilder: (context, i) {
      final item = items[i];
      return PosterCard(
        imageUrl: item.imageUrl,
        title: item.title,
        onTap: () => onTap(item),
        badge: showBadges ? LanguageBadge(catalogueOfItem(item)) : null,
      );
    },
  );
}

/// Grid of posters: three across on a phone (four or six sideways); on a
/// tablet as many as fit the width it is given with tiles at most
/// [kTabletPosterMaxTile] wide.
///
/// A widget around a `GridView.builder`, not a `ScrollView` itself: give it a
/// bounded height. As the direct child of a `SmartRefresher` it is laid out
/// 1,111,111 px tall and builds every item; use [posterGridView] there.
class PosterGrid extends StatelessWidget {
  const PosterGrid({
    super.key,
    required this.items,
    required this.onTap,
    this.showBadges = false,
    this.padding,
    this.shrinkWrap = false,
    this.physics,
    this.controller,
    this.overlayBuilder,
  });

  final List<SmallAnimeDetail> items;
  final void Function(SmallAnimeDetail) onTap;
  final bool showBadges;

  /// Null for the default: 16 at the sides on a phone, the page gutter on a
  /// tablet.
  final EdgeInsetsGeometry? padding;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final ScrollController? controller;
  final Widget Function(SmallAnimeDetail item)? overlayBuilder;

  @override
  Widget build(BuildContext context) {
    final pad = padding?.resolve(Directionality.of(context)) ??
        _posterGridPadding(context);
    return LayoutBuilder(
      builder: (context, c) => GridView.builder(
        controller: controller,
        physics: physics,
        shrinkWrap: shrinkWrap,
        padding: pad,
        gridDelegate: _gridDelegate(context, c.maxWidth, pad),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          return PosterCard(
            imageUrl: item.imageUrl,
            title: item.title,
            onTap: () => onTap(item),
            badge: showBadges ? LanguageBadge(catalogueOfItem(item)) : null,
            overlay: overlayBuilder?.call(item),
          );
        },
      ),
    );
  }
}

/// A titled horizontal row of posters. Renders nothing when [items] is empty.
class PosterRow extends StatelessWidget {
  const PosterRow({
    super.key,
    required this.title,
    required this.items,
    required this.onTap,
    this.showBadges = false,
    this.onSeeAll,
  });

  final String title;
  final List<SmallAnimeDetail> items;
  final void Function(SmallAnimeDetail) onTap;
  final bool showBadges;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final size = posterSize(context);
    final pad = pageGutter(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(left: pad, right: pad - 12),
            child: SectionHeader(title: title, onSeeAll: onSeeAll),
          ),
          SizedBox(
            height: size.height + kPosterCaptionHeight,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final item = items[i];
                return Padding(
                  padding: const EdgeInsets.only(right: kPosterGap),
                  child: PosterCard(
                    imageUrl: item.imageUrl,
                    title: item.title,
                    width: size.width,
                    height: size.height,
                    onTap: () => onTap(item),
                    badge:
                        showBadges ? LanguageBadge(catalogueOfItem(item)) : null,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Loading stand-in in [PosterGrid]'s shape: surface boxes, no shimmer.
class PosterGridPlaceholder extends StatelessWidget {
  const PosterGridPlaceholder({super.key, this.count = 12});

  final int count;

  @override
  Widget build(BuildContext context) {
    final pad = _posterGridPadding(context);
    return LayoutBuilder(
      builder: (context, c) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: pad,
        gridDelegate: _gridDelegate(context, c.maxWidth, pad),
        itemCount: count,
        itemBuilder: (context, i) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: 12,
              width: 60,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}
