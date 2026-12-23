import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/poster_badge.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

/// Radius of a wallpaper tile, and of the boxes that stand in for one.
const double kWallpaperTileRadius = 6;

/// Columns of the wallpaper grid, and of the skeleton that stands in for it,
/// when the tiles share [contentWidth]: the width the grid is given less its
/// side gutters.
///
/// A phone, turned sideways too, counts by its window as it always has. A
/// tablet counts from [contentWidth] (see [wallpaperColumnsForWidth]).
int wallpaperColumns(BuildContext context, double contentWidth) => context
        .isTabletUi
    ? wallpaperColumnsForWidth(contentWidth, tablet: true)
    : wallpaperColumnsForWidth(MediaQuery.sizeOf(context).width, tablet: false);

/// One wallpaper in the grid: its thumbnail, and `Live` on a live one.
///
/// It fills the box its parent gives it (the grid decides the shape). The
/// picture is the URL `wallpaperTileUrl` picks, decoded at the slot's width:
/// never the original, never the mp4, never a player. A live wallpaper with
/// no poster is the plain surface box with its badge, and opens like any
/// other.
class WallpaperTile extends StatelessWidget {
  const WallpaperTile({
    super.key,
    required this.wallpaper,
    required this.onTap,
    this.retryToken,
  });

  final Wallpaper wallpaper;
  final VoidCallback onTap;

  /// Passed to the picture: a change loads it again if it had failed.
  final Object? retryToken;

  @override
  Widget build(BuildContext context) {
    final live = wallpaper.isVideo;
    return Semantics(
      button: true,
      label: live ? 'Live wallpaper' : 'Wallpaper',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(kWallpaperTileRadius),
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            fit: StackFit.expand,
            children: [
              ContentImage(
                url: wallpaperTileUrl(wallpaper),
                cache: ContentCache.wallpapers,
                cacheWidth: wallpaperTileCacheWidth(
                  tileWidth: constraints.maxWidth,
                  devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                ),
                fit: BoxFit.cover,
                retryToken: retryToken,
              ),
              // The Kiro poster's hairline, over the picture.
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: KiroTokens.borderSm,
                    border: Border.fromBorderSide(
                        BorderSide(color: KiroTokens.outlineVariant)),
                  ),
                ),
              ),
              if (live)
                const Positioned(
                  left: KiroTokens.gutterXs,
                  top: KiroTokens.gutterXs,
                  // The tile's own label already says it.
                  child: ExcludeSemantics(child: LiveBadge()),
                ),
              // Over the picture and the badge, so a tap anywhere on the
              // tile is the tile's.
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `Live`, with a play arrow: the badge on a live wallpaper.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) =>
      const PosterBadge(label: 'Live', icon: Icons.play_arrow_rounded);
}

/// What the grid looks like before its first page: twelve still boxes in the
/// grid's own gutter, columns and gaps, each put into the shorter column as
/// a tile would be. No shimmer, no scrolling; a short window clips it.
class WallpaperGridSkeleton extends StatelessWidget {
  const WallpaperGridSkeleton({super.key});

  // The shapes of a page as it usually comes: mostly wallhaven's 16:9,
  // some portrait.
  static const _shapes = <double>[
    16 / 9,
    9 / 16,
    16 / 9,
    16 / 9,
    9 / 16,
    16 / 9
  ];
  static const _count = 12;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, constraints) {
        final columns =
            wallpaperColumns(context, constraints.maxWidth - 2 * gutter);
        final inner =
            constraints.maxWidth - 2 * gutter - kWallpaperGap * (columns - 1);
        final tile = inner.isFinite && inner > 0 ? inner / columns : 1.0;
        // Each box goes into the column that is shorter so far, the
        // leftmost on a tie: where the masonry would put a tile.
        final heights = List<double>.filled(columns, 0);
        final placed = List.generate(columns, (_) => <double>[]);
        for (var i = 0; i < _count; i++) {
          final aspect = _shapes[i % _shapes.length];
          var shortest = 0;
          for (var c = 1; c < columns; c++) {
            if (heights[c] < heights[shortest]) shortest = c;
          }
          placed[shortest].add(aspect);
          heights[shortest] += tile / aspect + kWallpaperGap;
        }
        // A scroll view only so a short window clips the boxes it cannot
        // fit instead of overflowing; it never moves.
        return SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns; c++) ...[
                if (c > 0) const SizedBox(width: kWallpaperGap),
                Expanded(
                  child: Column(
                    children: [
                      for (var i = 0; i < placed[c].length; i++) ...[
                        if (i > 0) const SizedBox(height: kWallpaperGap),
                        AspectRatio(
                          aspectRatio: placed[c][i],
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              color: KiroTokens.surfaceContainer,
                              borderRadius: BorderRadius.all(
                                  Radius.circular(kWallpaperTileRadius)),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      }),
    );
  }
}
