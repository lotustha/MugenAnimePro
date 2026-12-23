import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/app_list_row.dart';
import 'package:suraj_anime/widget/ui/app_sheet.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

// The Manga tab's sections, as the owner's mock draws them
// (docs/design/manga-home-redesign.html), from the anime Home's pieces:
// chips, the spotlight hero with its dots, "Latest updates" in the
// Continue-watching rhythm and "Trending" as Home's 3:4 poster row. The
// sections Manga had beyond the mock (Continue reading, recommendations,
// Popular) follow in the same language. Every section hides itself when
// it has nothing to show.

/// Opens the browse page for one genre.
void openMangaGenre(String genre) =>
    Get.toNamed(Routes.MANGA_BROWSE, arguments: {'genre': genre});

/// The quick genre chips: Action and Comedy (the mock's) when the catalogue
/// has them, the first genres otherwise; two at most.
List<String> mangaQuickGenres(List<String> genres) {
  String? find(String name) =>
      genres.where((g) => g.trim().toLowerCase() == name).firstOrNull;
  final picked = [
    for (final n in const ['action', 'comedy'])
      if (find(n) != null) find(n)!,
  ];
  for (final g in genres) {
    if (picked.length >= 2) break;
    if (!picked.contains(g)) picked.add(g);
  }
  return picked;
}

/// The line under a resume card's title: where in the chapter the reader
/// stopped ("Page 5 of 20"), else "Resume".
String mangaResumeSubtitle(MangaContinueEntry e) {
  final shown = e.page + 1;
  if (e.totalPages > 0) return 'Page $shown of ${e.totalPages}';
  if (e.page > 0) return 'Page $shown';
  return 'Resume';
}

/// The resume card's badge: "CH 12", or none when the number is unknown.
String? mangaResumeBadge(MangaContinueEntry e) {
  final n = e.chapterNumber.trim();
  return n.isEmpty || n == '0' ? null : 'CH $n';
}

/// The hero's corner tag, "NEW CHAPTER · CH 40": only when the listing
/// names its newest chapter by number.
String? mangaHeroChapterTag(MangaCard m) {
  final n = m.latestChapter?.number.trim() ?? '';
  return n.isEmpty ? null : 'NEW CHAPTER · CH $n';
}

/// "Ch 33" for a Latest updates card, when the chapter has a number.
String? mangaChapterBadge(MangaCard m) {
  final n = m.latestChapter?.number.trim() ?? '';
  return n.isEmpty ? null : 'Ch $n';
}

/// A section's frame: [kKiroSectionGap] above, the heading at the gutter,
/// [kKiroHeadingGap], then [child] (which pads itself).
class _Section extends StatelessWidget {
  const _Section({required this.heading, required this.child, super.key});
  final Widget heading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pad = pageGutter(context);
    return Padding(
      padding: const EdgeInsets.only(top: kKiroSectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
              padding: EdgeInsets.symmetric(horizontal: pad), child: heading),
          const SizedBox(height: kKiroHeadingGap),
          child,
        ],
      ),
    );
  }
}

/// A full grid of [items] in the redesign's tiles: the "See all" of a
/// shelf whose whole list the home already has.
class MangaShelfPage extends StatelessWidget {
  const MangaShelfPage(
      {super.key,
      required this.title,
      required this.items,
      this.showLatest = false});
  final String title;
  final List<MangaCard> items;
  final bool showLatest;

  static void open(String title, List<MangaCard> items,
          {bool showLatest = false}) =>
      Get.to(() =>
          MangaShelfPage(title: title, items: items, showLatest: showLatest));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KiroTokens.surface,
      appBar: AppBar(
        backgroundColor: KiroTokens.surfaceContainerLowest95,
        elevation: 0,
        foregroundColor: KiroTokens.onSurface,
        title: Text(title, style: KiroText.headlineMd),
      ),
      body: KiroScope(
        child: Builder(
          builder: (context) => CustomScrollView(
            key: const ValueKey('manga-shelf-page'),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(
                    horizontal: pageGutter(context),
                    vertical: KiroTokens.gutterLg),
                sliver: SliverGrid.builder(
                  gridDelegate: mangaGridDelegate(context),
                  itemCount: items.length,
                  itemBuilder: (_, i) => MangaCardTile(
                      key: ValueKey(items[i].slug),
                      m: items[i],
                      showLatest: showLatest),
                ),
              ),
              SliverToBoxAdapter(
                  child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 16)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- genre chips --------------------------------------------------------------

/// The mock's chip row (the anime Home's chips): All, selected, for the
/// home itself; two quick genres; then Genres, which lists them all. A genre
/// opens the catalogue browsed by it. Absent until the genre list is in.
class MangaGenreChips extends GetView<MangaHomeController> {
  const MangaGenreChips({super.key});

  static Future<void> pickGenre(BuildContext context, List<String> genres) =>
      AppSheet.show<void>(
        context,
        title: 'Genres',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Wrap(
            key: const ValueKey('manga-genre-picker'),
            spacing: KiroTokens.gutterSm,
            children: [
              for (final g in genres)
                SizedBox(
                  height: kKiroChipRowHeight,
                  child: KiroChip(
                    label: g,
                    onTap: () {
                      Navigator.of(context).pop();
                      openMangaGenre(g);
                    },
                  ),
                ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final genres = controller.genres.toList(growable: false);
      if (genres.isEmpty) return const SizedBox.shrink();
      final quick = mangaQuickGenres(genres);
      final pad = pageGutter(context);
      // The mock's 12 over the chips; the 5 under the 34 dp chips overhangs
      // into the next section so the 24 between them is exact (as on Home).
      return Padding(
        padding:
            const EdgeInsets.only(top: KiroTokens.gutterMd - kKiroChipSlack),
        child: SizedBox(
          height: kKiroChipRowHeight - kKiroChipSlack,
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: kKiroChipRowHeight,
            maxHeight: kKiroChipRowHeight,
            child: ListView(
              key: const ValueKey('manga-genre-row'),
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              children: [
                KiroChip(label: 'All', selected: true, onTap: () {}),
                for (final g in quick) ...[
                  const SizedBox(width: KiroTokens.gutterSm),
                  KiroChip(label: g, onTap: () => openMangaGenre(g)),
                ],
                const SizedBox(width: KiroTokens.gutterSm),
                KiroChip(
                  label: 'Genres',
                  trailing: Icons.expand_more,
                  onTap: () => pickGenre(context, genres),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

// ---- continue reading ---------------------------------------------------------

/// "Continue reading" in the anime Home's Continue watching cards (256 wide,
/// 16:9 art, CH badge, progress along the foot), the streak at the right of
/// the heading. Hidden when signed out, or with nothing in progress and no
/// streak. A title the 18+ lock hides is not on it, and one with nothing
/// else in progress reads as nothing in progress.
class MangaContinueSection extends GetView<MangaHomeController> {
  const MangaContinueSection({super.key});

  Future<void> _confirmRemove(
      BuildContext context, MangaContinueEntry e) async {
    final ok = await AppSheet.show<bool>(
      context,
      title: e.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppListRow(
            icon: Icons.info_outline,
            title: 'Details',
            onTap: () {
              Navigator.of(context).pop(false);
              openMangaDetail(e.slug,
                  title: e.title, thumbnail: e.thumbnail);
            },
          ),
          AppListRow(
            key: const ValueKey('continue-remove'),
            icon: Icons.delete_outline,
            title: 'Remove',
            titleColor: AppColors.danger,
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!await controller.removeFromHistory(e.slug)) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Couldn’t remove it. Try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      followMangaAdultLock();
      final entries = mangaShown(
          controller.continueEntries.value ?? const <MangaContinueEntry>[],
          (e) => e.slug);
      final streak = controller.streak.value;
      final hasEntries = entries.isNotEmpty;
      final showStreak = streak != null &&
          (streak.current > 0 ||
              streak.best > 0 ||
              streak.totalChaptersRead > 0);
      if (!hasEntries && !showStreak) return const SizedBox.shrink();
      final pad = pageGutter(context);
      final heading = KiroSectionHeading(
        title: hasEntries ? 'Continue reading' : 'Your reading',
        trailing: showStreak ? MangaStreakChip(streak: streak) : null,
      );
      if (!hasEntries) {
        return Padding(
          padding: EdgeInsets.fromLTRB(pad, kKiroSectionGap, pad, 0),
          child: heading,
        );
      }
      return _Section(
        heading: heading,
        child: SizedBox(
          height: KiroContinueWatching.stripHeight(context),
          child: ListView.separated(
            key: const ValueKey('manga-continue-row'),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(pad, 0, pad, KiroTokens.gutterXs),
            itemCount: entries.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: KiroTokens.gutterMd),
            itemBuilder: (context, i) {
              final e = entries[i];
              final thumb = e.thumbnail;
              return KiroResumeCard(
                key: ValueKey('manga-continue:${e.slug}'),
                title: e.title,
                imageUrl: thumb,
                art: thumb.isEmpty
                    ? null
                    : (context, width) => MangaCover(
                          url: thumb,
                          memCacheWidth:
                              context.cacheWidthFor(width).clamp(1, 800),
                          alignment: const Alignment(0, -0.4),
                          background: KiroTokens.surfaceContainerHigh,
                        ),
                badgeLabel: mangaResumeBadge(e),
                subtitle: mangaResumeSubtitle(e),
                progress: e.totalPages > 0 ? e.fraction : null,
                accentBadge: i == 0,
                actionIcon: Icons.menu_book_rounded,
                onTap: () => resumeMangaEntry(e),
                onLongPress: () => _confirmRemove(context, e),
              );
            },
          ),
        ),
      );
    });
  }
}

/// "🔥 5-day streak" as a tag: `on-surface` once today's chapter is read,
/// `on-surface-variant` until then.
class MangaStreakChip extends StatelessWidget {
  const MangaStreakChip({super.key, required this.streak});
  final MangaStreak streak;

  @override
  Widget build(BuildContext context) {
    final on = streak.todayDone;
    return Tooltip(
      message: on
          ? 'Read today · best ${streak.best} days'
          : 'Read a chapter today to keep your streak',
      child: DecoratedBox(
        key: const ValueKey('manga-streak-chip'),
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainerHigh,
          borderRadius: KiroTokens.borderXs,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.gutterSm, vertical: 2),
          child: Text(
            '🔥 ${streak.current}-day streak',
            maxLines: 1,
            style: KiroText.labelMd.copyWith(
              color: on ? KiroTokens.onSurface : KiroTokens.onSurfaceVariant,
              fontFeatures: KiroText.tabular,
            ),
          ),
        ),
      ),
    );
  }
}

// ---- spotlight hero ---------------------------------------------------------------

/// Height of the hero for its width: the mock's 4:5, held to 560 and to
/// three quarters of the window's height (a phone on its side), never under
/// 320.
double mangaHeroHeight(BuildContext context, double width) {
  final screen = MediaQuery.sizeOf(context).height;
  final cap = math.max(320.0, math.min(560.0, screen * 0.75));
  return math.min(width * 5 / 4, cap);
}

/// The decode width of a hero cover [width] wide.
int mangaHeroDecodeWidth(BuildContext context, double width) =>
    context.cacheWidthFor(width).clamp(1, 1440);

/// Warms the image cache with [m]'s cover at the hero's decode size (and
/// its CDN's headers), so the slide that brings it in never fades in a
/// blank frame.
void precacheMangaHero(BuildContext context, MangaCard m, double width) {
  final url = m.thumbnail;
  if (url.isEmpty) return;
  precacheImage(
    ResizeImage.resizeIfNeeded(
      mangaHeroDecodeWidth(context, width),
      null,
      CachedNetworkImageProvider(url, headers: ImageHeaders.forUrl(url)),
    ),
    context,
    onError: (_, __) {},
  );
}

/// The mock's editorial spotlight: the head of Trending (up to
/// [MangaHomeController.spotlightMax]) one at a time on a full-bleed cover,
/// with the dots under it. A block of its shape while the first home load
/// is on its way; absent with nothing to feature.
class MangaSpotlight extends GetView<MangaHomeController> {
  const MangaSpotlight({super.key, this.tab});

  /// The shell tab the page is on (the rotation holds still under others).
  final HomeTab? tab;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final items = c.spotlightItems;
      final loading = c.home.value == null && c.homeLoading.value;
      if (items.isEmpty && !loading) return const SizedBox.shrink();
      final pad = pageGutter(context);
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, KiroTokens.gutterXl, pad, 0),
        child: Semantics(
          label: 'Featured manga',
          container: true,
          child: items.isEmpty
              ? LayoutBuilder(
                  builder: (context, box) => KiroSkeleton(
                    key: const ValueKey('manga-hero-skeleton'),
                    width: double.infinity,
                    height: mangaHeroHeight(context, box.maxWidth),
                    radius: KiroTokens.borderMd,
                  ),
                )
              : KiroSpotlightRotator<MangaCard>(
                  items: items,
                  keyOf: (m) => m.slug,
                  tab: tab,
                  // 12 between the card and the 6 px dots in their 24 dp row.
                  dotsGap: KiroTokens.gutterMd - (24 - kDotSize) / 2,
                  dotActive: KiroTokens.primaryContainer,
                  dotInactive: KiroTokens.surfaceContainerHighest,
                  onShow: (m, next) {
                    c.wantDetail(m.slug);
                    if (next != null) c.wantDetail(next.slug);
                  },
                  precache: precacheMangaHero,
                  cardBuilder: (_, m) => MangaHeroCard(
                      key: ValueKey('manga-hero:${m.slug}'), m: m),
                ),
        ),
      );
    });
  }
}

/// One spotlight title: the cover under a cinematic scrim, the newest
/// chapter top-left, then the type and genres, the title, two lines of
/// synopsis, Read Now and My List.
class MangaHeroCard extends GetView<MangaHomeController> {
  const MangaHeroCard({super.key, required this.m});
  final MangaCard m;

  static String _oneLine(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final slug = m.slug;
    final title = m.title;
    final thumb = m.thumbnail;
    final type = m.type?.trim() ?? '';
    final tag = mangaHeroChapterTag(m);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final height = mangaHeroHeight(context, width);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () =>
            openMangaDetail(slug, title: title, thumbnail: thumb),
        child: KiroSlideBackdrop(
          decoration: BoxDecoration(
            color: KiroTokens.surfaceContainerLow,
            borderRadius: KiroTokens.borderMd,
            border: Border.all(color: KiroTokens.outlineVariant),
          ),
          clip: Clip.antiAlias,
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (thumb.isNotEmpty)
                  KiroSlidePart.art(
                    child: Semantics(
                      image: true,
                      label: '$title cover',
                      child: MangaCover(
                        url: thumb,
                        memCacheWidth: mangaHeroDecodeWidth(context, width),
                        alignment: Alignment.topCenter,
                        background: KiroTokens.surfaceContainerLow,
                      ),
                    ),
                  ),
                // from-surface-container-lowest via-…/85 to-transparent, over
                // the bottom three fifths.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: height * 0.6,
                  child: const KiroSlidePart.steady(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              KiroTokens.surfaceContainerLowest,
                              Color(0xD90A0E14),
                              Color(0x000A0E14),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (tag != null)
                  Positioned(
                    left: KiroTokens.gutterMd,
                    top: KiroTokens.gutterMd,
                    child: KiroSlidePart.text(child: _HeroTag(label: tag)),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(KiroTokens.gutterLg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Its own Obx: genres and synopsis land after the card.
                        KiroSlidePart.text(child: Obx(() {
                          final d = c.details[slug];
                          final genres = d?.genres.take(3).join(' · ') ?? '';
                          final synopsis = _oneLine(d?.description ?? '');
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (type.isNotEmpty || genres.isNotEmpty) ...[
                                Row(
                                  children: [
                                    if (type.isNotEmpty)
                                      KiroTag(
                                        label: titleCaseWord(type),
                                        fill: KiroTokens.surfaceContainerHigh,
                                      ),
                                    if (type.isNotEmpty && genres.isNotEmpty)
                                      const SizedBox(
                                          width: KiroTokens.gutterSm),
                                    if (genres.isNotEmpty)
                                      Flexible(
                                        child: Text(
                                          genres,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: KiroText.labelSm.copyWith(
                                            color: KiroTokens.onSurfaceVariant,
                                            fontFeatures: KiroText.tabular,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: KiroTokens.gutterXs),
                              ],
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.displayLgMobile,
                              ),
                              if (synopsis.isNotEmpty) ...[
                                const SizedBox(height: KiroTokens.gutterXs),
                                Text(
                                  synopsis,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: KiroText.bodySm.copyWith(
                                      color: KiroTokens.onSurfaceVariant),
                                ),
                              ] else if (c.detailPending(slug)) ...[
                                const SizedBox(height: KiroTokens.gutterXs),
                                const KiroTextSkeleton(lineHeight: 16),
                                const KiroTextSkeleton(
                                    lineHeight: 16, widthFactor: 0.6),
                              ],
                            ],
                          );
                        })),
                        const SizedBox(height: KiroTokens.gutterMd),
                        // The buttons hold still while the slide changes.
                        KiroSlidePart.steady(child: _HeroActions(m: m)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// The corner tag: a `tertiary` dot and label-sm on
/// `surface-container-lowest/85`, hairline, radius 4.
class _HeroTag extends StatelessWidget {
  const _HeroTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('manga-hero-tag'),
      decoration: BoxDecoration(
        color: const Color(0xD90A0E14),
        borderRadius: KiroTokens.borderXs,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterSm, vertical: KiroTokens.gutterXs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                  color: KiroTokens.tertiary, shape: BoxShape.circle),
              child: SizedBox(width: 6, height: 6),
            ),
            const SizedBox(width: KiroTokens.gutterXs),
            Text(
              label,
              maxLines: 1,
              style: KiroText.labelSm.copyWith(fontFeatures: KiroText.tabular),
            ),
          ],
        ),
      ),
    );
  }
}

/// Read Now ("Continue" once the title is in progress) and My List ("In My
/// List" with a tick when on), half the width each.
class _HeroActions extends GetView<MangaHomeController> {
  const _HeroActions({required this.m});
  final MangaCard m;

  Future<void> _toggle() async {
    if (await controller.toggleReadlist(m) == false) {
      AppNotice.show(
          title: 'Readlist',
          message: 'Couldn’t update your readlist. Try again.',
          icon: Icons.error_outline);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final cont = c.continueFor(m.slug);
      final listed = c.isListed(m.slug);
      final busy = c.readlistBusy.contains(m.slug);
      return Row(
        children: [
          Expanded(
            child: KiroButton(
              key: const ValueKey('manga-hero-read'),
              label: cont == null ? 'Read Now' : 'Continue',
              icon: Icons.menu_book,
              large: true,
              expand: true,
              semanticLabel: cont == null
                  ? 'Read ${m.title}'
                  : 'Continue ${m.title}, ${cont.chapterLabel}',
              onPressed: () => cont == null
                  ? openMangaDetail(m.slug,
                      title: m.title, thumbnail: m.thumbnail)
                  : resumeMangaEntry(cont),
            ),
          ),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: KiroButton(
              key: const ValueKey('manga-hero-list'),
              primary: false,
              large: true,
              sheetSpacing: true,
              expand: true,
              label: listed ? 'In My List' : 'My List',
              icon: listed ? Icons.check : Icons.add,
              loading: busy,
              semanticLabel: listed
                  ? 'Remove ${m.title} from your readlist'
                  : 'Add ${m.title} to your readlist',
              onPressed: _toggle,
            ),
          ),
        ],
      );
    });
  }
}

// ---- latest updates -----------------------------------------------------------------

/// Width of a Latest updates card (the mock's `w-44`) and its art's height
/// (`h-24`).
const double kMangaUpdateCardWidth = 176;
const double kMangaUpdateArtHeight = 96;

/// Height of a Latest updates card at the system text size: its border, the
/// art, 8 + the title line + 8.
double mangaUpdateCardHeight(BuildContext context) {
  final line = MediaQuery.textScalerOf(context).scale(15) * 20 / 15;
  return (2 + kMangaUpdateArtHeight + 2 * KiroTokens.gutterSm + line)
      .ceilToDouble();
}

/// "Latest updates" in the Continue-watching rhythm: landscape cards with
/// the cover under a scrim, the newest chapter on the art and the title
/// under it. See all lists every title the feed sent.
class MangaLatestShelf extends GetView<MangaHomeController> {
  const MangaLatestShelf({super.key});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final data = c.home.value;
      final loading = data == null && c.homeLoading.value;
      final items = data?.recent ?? const <MangaCard>[];
      if (items.isEmpty && !loading) return const SizedBox.shrink();
      final pad = pageGutter(context);
      return _Section(
        key: const ValueKey('manga-latest'),
        heading: KiroSectionHeading(
          title: 'Latest updates',
          onSeeAll: items.isEmpty
              ? null
              : () => MangaShelfPage.open('Latest updates', items,
                  showLatest: true),
        ),
        child: SizedBox(
          height: mangaUpdateCardHeight(context) + KiroTokens.gutterXs,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics:
                items.isEmpty ? const NeverScrollableScrollPhysics() : null,
            padding: EdgeInsets.fromLTRB(pad, 0, pad, KiroTokens.gutterXs),
            itemCount: items.isEmpty ? 4 : items.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: KiroTokens.gutterMd),
            itemBuilder: (_, i) => items.isEmpty
                ? const SizedBox(
                    width: kMangaUpdateCardWidth,
                    child: KiroSkeleton(key: ValueKey('manga-latest-skeleton')))
                : MangaUpdateCard(key: ValueKey(items[i].slug), m: items[i]),
          ),
        ),
      );
    });
  }
}

/// One Latest updates card: `surface-container`, hairline, radius 6; the
/// 96 dp art with a bottom scrim and "Ch 33" top-left; the title.
class MangaUpdateCard extends StatelessWidget {
  const MangaUpdateCard({super.key, required this.m});
  final MangaCard m;

  @override
  Widget build(BuildContext context) {
    final title = m.title;
    final thumb = m.thumbnail;
    final badge = mangaChapterBadge(m);
    return Semantics(
      button: true,
      label: [title, if (badge != null) badge].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openMangaDetail(m.slug,
            title: m.title, thumbnail: m.thumbnail),
        child: Container(
          width: kMangaUpdateCardWidth,
          decoration: BoxDecoration(
            color: KiroTokens.surfaceContainer,
            borderRadius: KiroTokens.borderSm,
            border: Border.all(color: KiroTokens.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: kMangaUpdateArtHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumb.isEmpty)
                      const ColoredBox(color: KiroTokens.surfaceContainerHigh)
                    else
                      MangaCover(
                        url: thumb,
                        memCacheWidth: context
                            .cacheWidthFor(kMangaUpdateCardWidth)
                            .clamp(1, 600),
                        alignment: Alignment.topCenter,
                        background: KiroTokens.surfaceContainerHigh,
                      ),
                    // from-surface-container-lowest/80 via-transparent.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          stops: [0, 0.5, 1],
                          colors: [
                            Color(0xCC0A0E14),
                            Color(0x000A0E14),
                            Color(0x000A0E14),
                          ],
                        ),
                      ),
                    ),
                    if (badge != null)
                      Positioned(
                        left: KiroTokens.gutterXs,
                        top: KiroTokens.gutterXs,
                        child: KiroTag(
                            label: badge, horizontal: KiroTokens.gutterXs),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(KiroTokens.gutterSm),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.titleMd,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- trending -----------------------------------------------------------------------

/// "Trending", as the anime Home's Trending now: one row of 3:4 posters
/// (more columns on a tablet) with the type as the tag, the title and the
/// first genre. See all lists the whole feed.
class MangaTrendingShelf extends GetView<MangaHomeController> {
  const MangaTrendingShelf({super.key});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final data = c.home.value;
      final loading = data == null && c.homeLoading.value;
      final items = data?.trending ?? const <MangaCard>[];
      if (items.isEmpty && !loading) return const SizedBox.shrink();
      final pad = pageGutter(context);
      return _Section(
        key: const ValueKey('manga-trending'),
        heading: KiroSectionHeading(
          title: 'Trending',
          onSeeAll: items.isEmpty
              ? null
              : () => MangaShelfPage.open('Trending', items),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: LayoutBuilder(builder: (context, box) {
            final cols = trendingColumns(context, box.maxWidth);
            final shown = items.take(cols).toList(growable: false);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < cols; i++) ...[
                  if (i > 0) const SizedBox(width: KiroTokens.gutterMd),
                  Expanded(
                    child: items.isEmpty
                        ? const KiroPosterSkeleton(
                            key: ValueKey('manga-trending-skeleton'))
                        : i < shown.length
                            ? MangaTrendingTile(
                                key: ValueKey(shown[i].slug), m: shown[i])
                            : const SizedBox.shrink(),
                  ),
                ],
              ],
            );
          }),
        ),
      );
    });
  }
}

/// A Trending tile: the poster with its type (MANHWA), the title, and the
/// first genre once the title's detail is in (the status if it has none).
class MangaTrendingTile extends GetView<MangaHomeController> {
  const MangaTrendingTile({super.key, required this.m});
  final MangaCard m;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final slug = m.slug;
    final title = m.title;
    final thumb = m.thumbnail;
    final type = m.type?.trim() ?? '';
    c.wantDetail(slug);
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () =>
            openMangaDetail(slug, title: title, thumbnail: thumb),
        child: KiroPosterFrame(
          title: title,
          tag: type.isEmpty ? null : type.toUpperCase(),
          art: thumb.isEmpty
              ? null
              : (context, width) => MangaCover(
                    url: thumb,
                    memCacheWidth: context.cacheWidthFor(width).clamp(1, 720),
                    background: KiroTokens.surfaceContainer,
                  ),
          subtitle: Obx(() {
            final genres = c.details[slug]?.genres ?? const <String>[];
            if (genres.isEmpty && c.detailPending(slug)) {
              return const KiroTextSkeleton(lineHeight: 16, widthFactor: 0.5);
            }
            return KiroPosterTile.subtitleText(
                genres.isNotEmpty ? genres.first : m.status);
          }),
        ),
      ),
    );
  }
}

// ---- poster rows ----------------------------------------------------------------

/// A titled row of the redesign's 3:4 posters: the type as the tag, the
/// title, the status under it. Lazy, and nothing at all when [items] is
/// empty.
class KiroMangaRail extends StatelessWidget {
  const KiroMangaRail({
    super.key,
    required this.title,
    required this.items,
    this.onSeeAll,
  });

  final String title;
  final List<MangaCard> items;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final size = homePosterSize(context);
    final pad = pageGutter(context);
    return _Section(
      heading: KiroSectionHeading(title: title, onSeeAll: onSeeAll),
      child: SizedBox(
        height: size.height + kiroPosterCaptionHeight(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pad),
          itemCount: items.length,
          separatorBuilder: (_, __) =>
              const SizedBox(width: KiroTokens.gutterMd),
          // The list gives each item its repaint boundary.
          itemBuilder: (_, i) => SizedBox(
            width: size.width,
            child: MangaCardTile(
              key: ValueKey(items[i].slug),
              m: items[i],
              posterHeight: size.height,
            ),
          ),
        ),
      ),
    );
  }
}

/// "Because you read `Title`" + "More in `Genre`" (whose See all browses the
/// genre). Each row hides itself until it has enough cards; nothing here
/// ever shows a spinner or an error.
class MangaRecommendSection extends GetView<MangaHomeController> {
  const MangaRecommendSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final because = controller.becauseRow;
      final more = controller.moreRow;
      if (because.isEmpty && more.isEmpty) return const SizedBox.shrink();
      final genre = controller.recTopGenre.value;
      return Column(
        key: const ValueKey('manga-recommend'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (because.isNotEmpty)
            KiroMangaRail(
                title: 'Because you read ${controller.recSeed.value!.title}',
                items: because),
          if (more.isNotEmpty)
            KiroMangaRail(
              title: 'More in $genre',
              items: more,
              onSeeAll: genre == null ? null : () => openMangaGenre(genre),
            ),
        ],
      );
    });
  }
}
