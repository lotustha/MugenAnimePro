import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart'
    show featuredColumns;
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart'
    show trendingBadge;
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_fade_swap.dart';
import 'package:suraj_anime/widget/kiro/kiro_genre_chips.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';

/// Widest the detail page's column gets: the mock's `max-w-md` (448) on a
/// phone, upright or sideways; the app's reading column on a tablet.
double detailMaxWidth(BuildContext context) =>
    context.isTabletUi ? kColumnMaxWidth : 448;

/// Horizontal padding that keeps the column at [detailMaxWidth], centred,
/// and never less than the mock's 16 page margin.
double detailSidePadding(BuildContext context, double width) {
  final max = detailMaxWidth(context);
  final free = (width - max) / 2;
  return free > 0 ? free + KiroTokens.pageMargin : KiroTokens.pageMargin;
}

/// "2,306".
String detailCount(int n) => NumberFormat.decimalPattern('en').format(n);

/// The header card's meta line: "22 Seasons · 393 eps" as the mock has it;
/// the type stands in for the seasons when there is only one.
String detailHeaderMeta(Anime a, {required int seasonCount}) => [
      seasonCount > 1 ? '$seasonCount Seasons' : capitaliseType(a.type),
      if (a.totalEpisodes > 0) '${a.totalEpisodes} eps',
    ].map((p) => p.trim()).where((p) => p.isNotEmpty).join(' · ');

/// The facts of the Overview's Details card, label then value; what the
/// header's meta line has no room for.
List<(String, String)> detailFacts(Anime a) => [
      ('Type', capitaliseType(a.type)),
      (
        'Episodes',
        [
          if (a.totalEpisodes > 0) '${a.totalEpisodes}',
          if (a.subbedEpisodes > 0) '${a.subbedEpisodes} Sub',
          if (a.dubbedEpisodes > 0) '${a.dubbedEpisodes} Dub',
        ].join(' · ')
      ),
      ('Duration', a.duration),
      ('Quality', a.quality),
      ('Age rating', a.ageRating),
      ('Status', a.status),
      ('Aired', a.aired),
      ('Premiered', a.premiered),
      // Studio and producers show together or not at all, as before.
      if (a.producers.isNotEmpty) ('Studio', a.studio),
    ].where((f) => f.$2.trim().isNotEmpty).toList();

/// The sticky top header: back at the left, search and the episode
/// notification bell at the right, 36 dp faces on `surface-container-lowest`
/// at 95% with a hairline under it.
class KiroDetailTopBar extends StatelessWidget implements PreferredSizeWidget {
  const KiroDetailTopBar({
    super.key,
    required this.onBack,
    required this.onSearch,
    required this.bell,
  });

  final VoidCallback onBack;
  final VoidCallback onSearch;

  /// The notification button; built by the page so it can follow the
  /// subscription.
  final Widget bell;

  /// 12 + 36 + 12 of the mock, plus its 1 px border.
  static const double height = 61;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: KiroTokens.surfaceContainerLowest95,
          border: Border(bottom: BorderSide(color: KiroTokens.outlineVariant)),
        ),
        child: LayoutBuilder(builder: (context, c) {
          // The 44 dp hit boxes overhang the 36 dp faces by 4: given back
          // so the faces sit 16 in, level with the column under them.
          final side = detailSidePadding(context, c.maxWidth) - 4;
          return Padding(
            padding: EdgeInsets.fromLTRB(side, top + 8, side, 8 + 1),
            child: SizedBox(
              height: 44,
              child: Row(
                children: [
                  KiroIconButton(
                    icon: Icons.arrow_back,
                    tooltip: 'Go back',
                    onPressed: onBack,
                  ),
                  const Spacer(),
                  KiroIconButton(
                    icon: Icons.search,
                    tooltip: 'Search anime and manga',
                    onPressed: onSearch,
                  ),
                  bell,
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// The compact split header card: the 3:4 poster on five of twelve columns
/// with its language tag, and beside it the meta line, the title, the genres
/// and the rating chip.
class KiroDetailSummary extends StatelessWidget {
  const KiroDetailSummary({
    super.key,
    required this.item,
    required this.anime,
    required this.seasonCount,
    required this.loading,
    required this.rating,
    this.ratingLoading = false,
    this.showRating = true,
    this.onGenre,
  });

  /// The tapped item: its catalogue gives the language tag.
  final SmallAnimeDetail item;
  final Anime anime;
  final int seasonCount;

  /// The details are still on their way: the meta and genre lines are
  /// placeholders.
  final bool loading;
  final RatingSummary rating;

  /// The rating is still on its way: a chip-shaped placeholder, not
  /// "Not rated" turning into a score.
  final bool ratingLoading;

  /// False leaves the rating chip out altogether: a title whose ratings
  /// are not shown to this viewer must not read "Not rated" either.
  final bool showRating;

  /// Test seam for a genre tap (search by default).
  final ValueChanged<String?>? onGenre;

  static const posterKey = ValueKey('detail-poster');

  @override
  Widget build(BuildContext context) {
    final meta = detailHeaderMeta(anime, seasonCount: seasonCount);
    return Semantics(
      container: true,
      label: 'Anime summary',
      child: LayoutBuilder(builder: (context, c) {
        final cols = featuredColumns(c.maxWidth);
        final posterHeight = cols.poster * 4 / 3;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  key: posterKey,
                  width: cols.poster,
                  height: posterHeight,
                  child: _Poster(item: item, anime: anime, width: cols.poster),
                ),
              ),
              const SizedBox(width: KiroTokens.gutterMd),
              SizedBox(
                width: cols.text,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: posterHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // While loading, the list item's episode count is
                          // not the show's: a bar, not a number that changes.
                          if (loading || meta.isNotEmpty)
                            KiroFadeSwap(
                              ready: !loading,
                              placeholder: const KiroTextSkeleton(
                                  lineHeight: 14, widthFactor: 0.6),
                              child: Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.labelSm.copyWith(
                                  color: KiroTokens.onSurfaceVariant,
                                  fontFeatures: KiroText.tabular,
                                ),
                              ),
                            ),
                          const SizedBox(height: KiroTokens.gutterXs),
                          Semantics(
                            header: true,
                            child: Text(
                              anime.title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: KiroText.headlineLg,
                            ),
                          ),
                          if (loading || anime.genres.isNotEmpty) ...[
                            const SizedBox(height: KiroTokens.gutterSm),
                            KiroFadeSwap(
                              ready: !loading,
                              animateSize: true,
                              placeholder: const _GenreChipsSkeleton(),
                              child: KiroGenreChips(
                                genres: anime.genres,
                                onOpen: onGenre,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (showRating) ...[
                        const SizedBox(height: KiroTokens.gutterSm),
                        KiroFadeSwap(
                          ready: !ratingLoading,
                          placeholder: const _RatingChipSkeleton(),
                          child: KiroRatingChip(rating: rating),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

/// Three pills the size of genre chips, so the chips land where they stood.
class _GenreChipsSkeleton extends StatelessWidget {
  const _GenreChipsSkeleton();

  @override
  Widget build(BuildContext context) {
    const pill = BorderRadius.all(Radius.circular(KiroGenreChips.height / 2));
    return const Wrap(
      key: ValueKey('detail-genres-skeleton'),
      spacing: 6,
      runSpacing: 6,
      children: [
        KiroSkeleton(width: 62, height: KiroGenreChips.height, radius: pill),
        KiroSkeleton(width: 54, height: KiroGenreChips.height, radius: pill),
        KiroSkeleton(width: 70, height: KiroGenreChips.height, radius: pill),
      ],
    );
  }
}

/// The rating chip's outline with a bar for its numbers.
class _RatingChipSkeleton extends StatelessWidget {
  const _RatingChipSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('detail-rating-skeleton'),
      padding: const EdgeInsets.symmetric(
          horizontal: KiroTokens.gutterSm, vertical: KiroTokens.gutterXs),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderSm,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star, size: 16, color: KiroTokens.outlineVariant),
          SizedBox(width: KiroTokens.gutterSm),
          SizedBox(
            width: 56,
            child: KiroTextSkeleton(lineHeight: 20),
          ),
        ],
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.item, required this.anime, required this.width});
  final SmallAnimeDetail item;
  final Anime anime;
  final double width;

  @override
  Widget build(BuildContext context) {
    final badge = trendingBadge(item);
    final url = anime.imageUrl;
    return Semantics(
      image: true,
      label: '${anime.title} key visual',
      child: Container(
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainerLow,
          borderRadius: KiroTokens.borderMd,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url.isNotEmpty)
              Image(
                image: ResizeImage.resizeIfNeeded(
                  context.cacheWidthFor(width).clamp(1, 1440),
                  null,
                  CachedNetworkImageProvider(url),
                ),
                fit: BoxFit.cover,
                // object-top
                alignment: Alignment.topCenter,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            Positioned(
              left: KiroTokens.gutterXs,
              top: KiroTokens.gutterXs,
              child: KiroTag(
                label: badge,
                accent: badge != 'SUB',
                horizontal: KiroTokens.gutterXs,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The rating chip: a filled `tertiary` star, the average (label-md) and the
/// count (body-sm). Below [kMinRatingsToShowAverage] votes the average is
/// withheld, as everywhere ratings are shown.
class KiroRatingChip extends StatelessWidget {
  const KiroRatingChip({super.key, required this.rating});
  final RatingSummary rating;

  @override
  Widget build(BuildContext context) {
    final shown = shouldShowAverage(rating.count);
    final value = shown ? rating.average.toStringAsFixed(1) : 'Not rated';
    final count = rating.count > 0 ? '(${detailCount(rating.count)})' : '';
    final label = shown
        ? 'Rated $value out of 5 from ${detailCount(rating.count)} ratings'
        : rating.count > 0
            ? 'Not enough ratings yet, ${rating.count} so far'
            : 'Not rated yet';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterSm, vertical: KiroTokens.gutterXs),
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainer,
          borderRadius: KiroTokens.borderSm,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star, size: 16, color: KiroTokens.tertiary),
            const SizedBox(width: KiroTokens.gutterSm),
            Flexible(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.labelMd.copyWith(
                      color: KiroTokens.onSurface,
                      fontFeatures: KiroText.tabular)),
            ),
            if (count.isNotEmpty) ...[
              const SizedBox(width: KiroTokens.gutterSm),
              Flexible(
                child: Text(count,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.bodySm.copyWith(
                        color: KiroTokens.onSurfaceVariant,
                        fontFeatures: KiroText.tabular)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The primary action row: Play (or Resume) filling the width, the My List
/// toggle, and the 44 dp download square.
class KiroDetailActions extends StatelessWidget {
  const KiroDetailActions({
    super.key,
    required this.title,
    required this.playLabel,
    required this.showPlay,
    required this.playLoading,
    required this.onPlay,
    required this.saved,
    required this.onToggleList,
    required this.onDownload,
    this.showDownload = true,
  });

  final String title;
  final String playLabel;

  /// False once the details say there is nothing to play.
  final bool showPlay;

  /// False where there is nothing to download from (a title that is closed
  /// to this viewer): the row is then Play and List, or List alone.
  final bool showDownload;
  final bool playLoading;
  final VoidCallback onPlay;
  final bool saved;
  final VoidCallback onToggleList;
  final VoidCallback onDownload;

  static const playKey = ValueKey('detail-play');
  static const listKey = ValueKey('detail-list');
  static const downloadKey = ValueKey('detail-download');

  @override
  Widget build(BuildContext context) {
    final list = KiroButton(
      key: listKey,
      primary: false,
      large: true,
      expand: !showPlay,
      label: saved ? 'Saved' : 'List',
      icon: saved ? Icons.check : Icons.add,
      semanticLabel:
          saved ? 'Remove $title from My List' : 'Add $title to My List',
      onPressed: onToggleList,
    );
    return Row(
      children: [
        if (showPlay)
          Expanded(
            child: KiroButton(
              key: playKey,
              large: true,
              expand: true,
              loading: playLoading,
              label: playLabel,
              icon: Icons.play_arrow,
              onPressed: onPlay,
            ),
          ),
        if (showPlay) ...[
          const SizedBox(width: KiroTokens.gutterSm),
          list,
        ] else
          Expanded(child: list),
        if (showDownload) ...[
          const SizedBox(width: KiroTokens.gutterSm),
          KiroIconButton(
            key: downloadKey,
            icon: Icons.download,
            tooltip: 'Download episodes for offline viewing',
            faceSize: 44,
            fill: KiroTokens.surfaceContainerHigh,
            onPressed: onDownload,
          ),
        ],
      ],
    );
  }
}

/// The segmented control over the sections: three equal tabs in a
/// `surface-container` well, the selected one an `inverse-surface` pill.
///
/// Drawn at the mock's size (8 + a label-md line + 8 in a 4 px well) while
/// each tab takes taps over at least 44 dp of height.
class KiroDetailTabs extends StatelessWidget {
  const KiroDetailTabs({
    super.key,
    required this.selected,
    required this.reviewsLabel,
    required this.onSelect,
  });

  final DetailTab selected;
  final String reviewsLabel;
  final ValueChanged<DetailTab> onSelect;

  static ValueKey<String> keyOf(DetailTab tab) => ValueKey('detail-tab:$tab');

  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(12) * 16 / 12;
    final face = KiroTokens.gutterSm * 2 + line;
    final well = face + 4 * 2 + 2;
    final hit = well < 44 ? 44.0 : well;
    final labels = {
      DetailTab.overview: 'Overview',
      DetailTab.episodes: 'Episodes',
      DetailTab.reviews: reviewsLabel,
    };
    return Semantics(
      container: true,
      label: 'Anime detail sections',
      child: SizedBox(
        height: hit,
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: Container(
                  height: well,
                  decoration: BoxDecoration(
                    color: KiroTokens.surfaceContainer,
                    borderRadius: KiroTokens.borderSm,
                    border: Border.all(color: KiroTokens.outlineVariant),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4 + 1),
                child: Row(
                  children: [
                    for (final tab in DetailTab.values) ...[
                      if (tab.index > 0)
                        const SizedBox(width: KiroTokens.gutterXs),
                      Expanded(
                        child: _Tab(
                          key: keyOf(tab),
                          label: labels[tab]!,
                          selected: tab == selected,
                          faceHeight: face,
                          onTap: () => onSelect(tab),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.label,
    required this.selected,
    required this.faceHeight,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final double faceHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedContainer(
            duration: KiroTokens.stateChange,
            curve: KiroTokens.stateChangeCurve,
            height: faceHeight,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? KiroTokens.inverseSurface : Colors.transparent,
              borderRadius: KiroTokens.borderXs,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KiroText.labelMd.copyWith(
                color: selected
                    ? KiroTokens.inverseOnSurface
                    : KiroTokens.onSurfaceVariant,
                fontFeatures: KiroText.tabular,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
