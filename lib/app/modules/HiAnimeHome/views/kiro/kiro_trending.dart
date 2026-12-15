import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_preview_sheet.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The poster badge of Trending now: HINDI for the Hindi catalogue; for
/// Sub/Dub, DUB when the title has dubbed episodes, else SUB.
String trendingBadge(SmallAnimeDetail item) => switch (catalogueOfItem(item)) {
      CatalogueId.hindi => 'HINDI',
      CatalogueId.anikoto => (item.dubCount ?? 0) > 0 ? 'DUB' : 'SUB',
    };

/// Columns of the grid: the mock's 3 on a phone; on a tablet as many
/// tiles of at most 150 dp as fit, never fewer than 3.
int trendingColumns(BuildContext context, double width) => context.isTabletUi
    ? columnsForWidth(width, maxTile: 150, gap: KiroTokens.gutterMd, min: 3)
    : 3;

/// "Trending now": the community trending list ("Top 10 this week"'s data),
/// one row of the mock's 3:4 poster grid. The list is the Hindi backend's,
/// so like the shelf it came from it is shown under All and Hindi.
class KiroTrending extends StatelessWidget {
  const KiroTrending({super.key, required this.controller, this.onSeeAll});
  final HiAnimeHomeController controller;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pad = pageGutter(context);
    return Obx(() {
      if (!c.showHindiShelves) return const SizedBox.shrink();
      final items = c.bestWeek.toList(growable: false);
      if (items.isEmpty && c.bestSettled.value) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, kKiroSectionGap, pad, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            KiroSectionHeading(
                title: 'Trending now',
                onSeeAll: items.isEmpty ? null : onSeeAll),
            const SizedBox(height: kKiroHeadingGap),
            LayoutBuilder(builder: (context, constraints) {
              final cols = trendingColumns(context, constraints.maxWidth);
              final shown = items.take(cols).toList(growable: false);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < cols; i++) ...[
                    if (i > 0) const SizedBox(width: KiroTokens.gutterMd),
                    Expanded(
                      child: items.isEmpty
                          ? const _TileSkeleton()
                          : i < shown.length
                              ? KiroTrendingTile(item: shown[i], controller: c)
                              : const SizedBox.shrink(),
                    ),
                  ],
                ],
              );
            }),
          ],
        ),
      );
    });
  }
}

/// One tile: the 3:4 poster (radius 6, hairline, badge top-left), the title
/// (title-md, one line) and its first genre (body-sm).
class KiroTrendingTile extends StatelessWidget {
  const KiroTrendingTile(
      {super.key, required this.item, required this.controller});
  final SmallAnimeDetail item;
  final HiAnimeHomeController controller;

  @override
  Widget build(BuildContext context) {
    final facts = controller.facts;
    facts.want(item);
    return KiroPosterTile(
      item: item,
      onTap: () => showHomePreview(MixedCard(item)),
      subtitle: Obx(() {
        final genre = facts[item.detailUrl]?.firstGenre;
        if (genre == null && facts.pending(item.detailUrl)) {
          return const KiroTextSkeleton(lineHeight: 16, widthFactor: 0.5);
        }
        return KiroPosterTile.subtitleText(
            genre ?? capitaliseType(item.type ?? ''));
      }),
    );
  }
}

/// The mock's 3:4 poster tile, wherever a grid of titles is drawn (Trending
/// now, the detail page's "More like this"): the poster (radius 6, hairline,
/// [trendingBadge] top-left), the title (title-md, one line), then
/// [subtitle] -- a genre, usually [subtitleText].
class KiroPosterTile extends StatelessWidget {
  const KiroPosterTile({
    super.key,
    required this.item,
    required this.onTap,
    required this.subtitle,
  });
  final SmallAnimeDetail item;
  final VoidCallback onTap;
  final Widget subtitle;

  /// The usual [subtitle]: body-sm in `on-surface-variant`, one line.
  static Widget subtitleText(String text) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant),
      );

  @override
  Widget build(BuildContext context) {
    final badge = trendingBadge(item);
    return Semantics(
      button: true,
      label: item.title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: KiroPosterFrame(
          title: item.title,
          subtitle: subtitle,
          tag: badge,
          tagAccent: badge != 'SUB',
          art: item.imageUrl.isEmpty
              ? null
              : (context, width) => Image(
                    image: ResizeImage.resizeIfNeeded(
                      context.cacheWidthFor(width).clamp(1, 1080),
                      null,
                      CachedNetworkImageProvider(item.imageUrl),
                    ),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
        ),
      ),
    );
  }
}

/// Height of a [KiroPosterFrame]'s caption at the system text size: 4, the
/// title-md line, 4, the body-sm line.
double kiroPosterCaptionHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return (KiroTokens.gutterXs +
          scaler.scale(15) * 20 / 15 +
          KiroTokens.gutterXs +
          scaler.scale(12) * 16 / 12)
      .ceilToDouble();
}

/// The mock's 3:4 poster tile without its data: the poster box (radius 6,
/// hairline, `surface-container` under [art], [overlay] over it and [tag]
/// top-left), the title (title-md, one line), then [subtitle]. What
/// [KiroPosterTile] draws an anime in, and the Manga tab a manga.
///
/// The poster is 3:4 to the tile's width, or [posterHeight] tall when given
/// (a row of fixed-size posters). No gesture of its own.
class KiroPosterFrame extends StatelessWidget {
  const KiroPosterFrame({
    super.key,
    required this.title,
    required this.subtitle,
    this.art,
    this.tag,
    this.tagAccent = true,
    this.overlay,
    this.posterHeight,
  });

  final String title;
  final Widget subtitle;

  /// The art, given the poster's width (for the decode size).
  final Widget Function(BuildContext context, double width)? art;
  final String? tag;
  final bool tagAccent;
  final Widget? overlay;
  final double? posterHeight;

  @override
  Widget build(BuildContext context) {
    final t = tag;
    final o = overlay;
    final paint = art;
    final box = LayoutBuilder(
      builder: (context, c) => Container(
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainer,
          borderRadius: KiroTokens.borderSm,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (paint != null) paint(context, c.maxWidth),
            if (o != null) o,
            if (t != null && t.isNotEmpty)
              Positioned(
                left: KiroTokens.gutterXs,
                top: KiroTokens.gutterXs,
                child: KiroTag(
                  label: t,
                  accent: tagAccent,
                  horizontal: KiroTokens.gutterXs,
                ),
              ),
          ],
        ),
      ),
    );
    final h = posterHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        h == null
            ? AspectRatio(aspectRatio: 3 / 4, child: box)
            : SizedBox(height: h, child: box),
        const SizedBox(height: KiroTokens.gutterXs),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: KiroText.titleMd,
        ),
        const SizedBox(height: KiroTokens.gutterXs),
        subtitle,
      ],
    );
  }
}

/// A grid of [KiroPosterFrame]s: as many columns as keep a tile at most
/// [maxTile] wide (never fewer than [minColumns]), each row exactly a 3:4
/// poster plus [captionHeight], so nothing is left blank under a tile and
/// nothing is cut.
class KiroPosterGridDelegate extends SliverGridDelegate {
  const KiroPosterGridDelegate({
    required this.maxTile,
    required this.captionHeight,
    this.minColumns = 3,
    this.gap = KiroTokens.gutterMd,
    this.rowGap = KiroTokens.gutterLg,
  });

  final double maxTile;
  final double captionHeight;
  final int minColumns;
  final double gap;
  final double rowGap;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final cols =
        columnsForWidth(width, maxTile: maxTile, gap: gap, min: minColumns);
    final tile =
        ((width - (cols - 1) * gap) / cols).clamp(0.0, double.infinity);
    final height = tile * 4 / 3 + captionHeight;
    return SliverGridRegularTileLayout(
      crossAxisCount: cols,
      mainAxisStride: height + rowGap,
      crossAxisStride: tile + gap,
      childMainAxisExtent: height,
      childCrossAxisExtent: tile,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(KiroPosterGridDelegate oldDelegate) =>
      oldDelegate.maxTile != maxTile ||
      oldDelegate.captionHeight != captionHeight ||
      oldDelegate.minColumns != minColumns ||
      oldDelegate.gap != gap ||
      oldDelegate.rowGap != rowGap;
}

/// A poster tile on its way: the 3:4 block and the two text lines.
class KiroPosterSkeleton extends StatelessWidget {
  const KiroPosterSkeleton({super.key, this.posterHeight});
  final double? posterHeight;

  @override
  Widget build(BuildContext context) {
    final h = posterHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        h == null
            ? const AspectRatio(aspectRatio: 3 / 4, child: KiroSkeleton())
            : SizedBox(height: h, child: const KiroSkeleton()),
        const SizedBox(height: KiroTokens.gutterXs),
        const KiroTextSkeleton(lineHeight: 20, widthFactor: 0.8),
        const SizedBox(height: KiroTokens.gutterXs),
        const KiroTextSkeleton(lineHeight: 16, widthFactor: 0.5),
      ],
    );
  }
}

class _TileSkeleton extends StatelessWidget {
  const _TileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      key: ValueKey('trending-skeleton'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(aspectRatio: 3 / 4, child: KiroSkeleton()),
        SizedBox(height: KiroTokens.gutterXs),
        KiroTextSkeleton(lineHeight: 20, widthFactor: 0.8),
        SizedBox(height: KiroTokens.gutterXs),
        KiroTextSkeleton(lineHeight: 16, widthFactor: 0.5),
      ],
    );
  }
}
