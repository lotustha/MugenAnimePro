import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shimmer/shimmer.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/empty_state.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

export 'package:suraj_anime/widget/ui/paged_list.dart';

// Shared manga widgets: covers, cards, rails, the continue card and the
// infinite-scroll pager. Badge colours keep their meaning
// (type, status); everything else is the shared palette.

/// Opens a title's detail page. [title] and [thumbnail], what the tapped card
/// already shows, let the page draw them at once while the rest loads.
void openMangaDetail(String slug, {String? title, String? thumbnail}) {
  MangaSeed.put(slug, title: title, thumbnail: thumbnail);
  Get.toNamed(Routes.MANGA_DETAIL, arguments: slug);
}

/// The title and cover a detail page opens with, before its own load: the
/// card that was tapped knew them. A handful, newest last.
class MangaSeed {
  MangaSeed._();
  static final _seeds = <String, ({String title, String thumbnail})>{};

  static void put(String slug, {String? title, String? thumbnail}) {
    final t = title?.trim() ?? '';
    final th = thumbnail?.trim() ?? '';
    if (slug.isEmpty || (t.isEmpty && th.isEmpty)) return;
    _seeds.remove(slug);
    _seeds[slug] = (title: t, thumbnail: th);
    while (_seeds.length > 24) {
      _seeds.remove(_seeds.keys.first);
    }
  }

  static ({String title, String thumbnail})? of(String slug) => _seeds[slug];

  @visibleForTesting
  static void clear() => _seeds.clear();
}

// ---- images ---------------------------------------------------------------

/// A manga cover with the CDN headers attached (mangabats' CDN refuses
/// requests without its Referer). Keyed on whether headers are known, so a
/// cover that painted before a payload registered its host remounts once
/// they arrive.
class MangaCover extends StatelessWidget {
  final String url;
  final int memCacheWidth;
  final Alignment alignment;

  /// What shows while the art loads, or when it can't.
  final Color background;
  const MangaCover(
      {super.key,
      required this.url,
      this.memCacheWidth = 300,
      this.alignment = Alignment.center,
      this.background = AppColors.surface});

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return Container(color: background);
    final headers = ImageHeaders.forUrl(url);
    return CachedNetworkImage(
      key: ValueKey('$url#${headers != null}'),
      imageUrl: url,
      httpHeaders: headers,
      fit: BoxFit.cover,
      alignment: alignment,
      memCacheWidth: memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 90),
      // The package fades the placeholder out over a second unless told
      // otherwise, so the plain box lingered over art that had loaded.
      fadeOutDuration: const Duration(milliseconds: 160),
      placeholderFadeInDuration: Duration.zero,
      placeholder: (_, __) => Container(color: background),
      errorWidget: (_, __, ___) => Container(
        color: background,
        child: const Icon(Icons.broken_image, color: AppColors.textMuted),
      ),
    );
  }
}

/// A label on a cover: a black scrim over the art, with [color] as its text
/// and hairline only (never its fill).
Widget mangaBadge(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 0.5),
      ),
      child: Text(text,
          maxLines: 1,
          style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              height: 1.1)),
    );

Color mangaTypeColor(String type) => switch (type.toLowerCase()) {
      'manhwa' => AppColors.hiAnimeSecondary,
      'manhua' => AppColors.partyAccent,
      'webtoons' || 'webtoon' => AppColors.gold,
      _ => AppColors.brand,
    };

Color mangaStatusColor(String status) {
  final s = status.toLowerCase();
  if (s.contains('finish') || s.contains('complete')) return AppColors.success;
  if (s.contains('hiatus') || s.contains('hold')) return AppColors.gold;
  if (s.contains('discontinued') || s.contains('cancel')) {
    return AppColors.danger;
  }
  return AppColors.hiAnimeSecondary;
}

// ---- cards ------------------------------------------------------------------

/// Poster tile for grids and rails: cover with type/status (or latest
/// chapter) badges, then the title. Fills its cell width. Opens the detail.
class MangaCardTile extends StatefulWidget {
  final MangaCard m;

  /// Show the latest chapter ("Ch 112") instead of the status badge.
  final bool showLatest;

  /// A fixed poster height (rails); without it the cover is 2:3 and fills
  /// the cell, as in the grids (3:4 inside the redesign).
  final double? posterHeight;
  const MangaCardTile(
      {super.key,
      required this.m,
      this.showLatest = false,
      this.posterHeight});

  @override
  State<MangaCardTile> createState() => _MangaCardTileState();
}

// Keeps what it built for as long as it is asked for the same thing. A list
// that rebuilds (the next page of a grid arriving, the page around a rail
// changing) hands every tile already on it a new widget for the same card;
// handing Flutter the same subtree back lets it skip the cover, the badges
// and the title instead of building them all again. What the kept subtree
// reads of the context ([KiroScope]) is part of the check, so it cannot go
// stale against it.
//
// Inside [KiroScope] (the Manga tab) the tile is the redesign's
// [KiroPosterFrame]: a 3:4 poster with the type as its tag (MANHWA), the
// title, and the status (or the latest chapter) under it. Elsewhere it
// keeps its look.
class _MangaCardTileState extends State<MangaCardTile> {
  Widget? _built;
  MangaCard? _m;
  bool? _showLatest;
  double? _posterHeight;
  bool? _headersKnown;
  bool? _kiro;

  @override
  void reassemble() {
    super.reassemble();
    _built = null;
  }

  Widget _sized(Widget art) => widget.posterHeight == null
      ? AspectRatio(aspectRatio: 2 / 3, child: art)
      : SizedBox(
          height: widget.posterHeight, width: double.infinity, child: art);

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    // The cover remounts once its CDN headers are known ([MangaCover]), so
    // a tile kept from before they arrived is built again.
    final headersKnown = ImageHeaders.forUrl(m.thumbnail) != null;
    final kiro = KiroScope.of(context);
    final built = _built;
    if (built != null &&
        identical(m, _m) &&
        widget.showLatest == _showLatest &&
        widget.posterHeight == _posterHeight &&
        kiro == _kiro &&
        headersKnown == _headersKnown) {
      return built;
    }
    _m = m;
    _showLatest = widget.showLatest;
    _posterHeight = widget.posterHeight;
    _kiro = kiro;
    _headersKnown = headersKnown;
    return _built = kiro ? _kiroTile() : _tile();
  }

  Widget _kiroTile() {
    final m = widget.m;
    final slug = m.slug;
    // Read once: a tile reads its card's title once per build.
    final title = m.title;
    final thumb = m.thumbnail;
    final type = m.type ?? '';
    final latest = m.latestChapter?.label ?? '';
    final subtitle = widget.showLatest && latest.isNotEmpty
        ? latest
        : (m.status.isNotEmpty ? m.status : latest);
    final height = widget.posterHeight;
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
          subtitle: KiroPosterTile.subtitleText(subtitle),
          tag: type.isEmpty ? null : type.toUpperCase(),
          posterHeight: height,
          art: thumb.isEmpty
              ? null
              : (context, width) => MangaCover(
                    url: thumb,
                    memCacheWidth: context.cacheWidthFor(width).clamp(1, 720),
                    background: KiroTokens.surfaceContainer,
                  ),
        ),
      ),
    );
  }

  Widget _tile() {
    final m = widget.m;
    final showLatest = widget.showLatest;
    final type = m.type ?? '';
    final latest = m.latestChapter?.label ?? '';
    return GestureDetector(
      onTap: () =>
          openMangaDetail(m.slug, title: m.title, thumbnail: m.thumbnail),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Flexible, not fixed: the cell height is set by the grid's
          // childAspectRatio, so the poster yields the space the title needs
          // at large font scales.
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: _sized(
                Stack(
                  fit: StackFit.expand,
                  children: [
                    MangaCover(url: m.thumbnail),
                    if (type.isNotEmpty)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: mangaBadge(
                            titleCaseWord(type), mangaTypeColor(type)),
                      ),
                    if (showLatest && latest.isNotEmpty)
                      Positioned(
                        bottom: 6,
                        left: 6,
                        child: mangaBadge(latest, AppColors.success),
                      )
                    else if (!showLatest && m.status.isNotEmpty)
                      Positioned(
                        bottom: 6,
                        left: 6,
                        child: mangaBadge(
                            m.status, mangaStatusColor(m.status)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(m.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text)),
        ],
      ),
    );
  }
}

/// Section heading for the manga pages: the shared [SectionHeader], padded to
/// the page gutter.
class MangaSectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const MangaSectionHeader({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pageGutter(context)),
      child: SectionHeader(title: title, trailing: trailing),
    );
  }
}

/// Height of a rail: the poster plus room for a two-line title.
double mangaRailHeight(BuildContext context) =>
    posterSize(context).height + 46;

/// Horizontal rail of [MangaCardTile]s; nothing when [items] is empty.
class MangaRail extends StatelessWidget {
  final String title;
  final List<MangaCard> items;
  final bool showLatest;
  const MangaRail({
    super.key,
    required this.title,
    required this.items,
    this.showLatest = false,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final size = posterSize(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MangaSectionHeader(title: title),
        SizedBox(
          height: mangaRailHeight(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: pageGutter(context)),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: kPosterGap),
            // No repaint boundary of its own: the list already gives each
            // item one.
            itemBuilder: (_, i) => SizedBox(
              width: size.width,
              child: MangaCardTile(
                  m: items[i],
                  showLatest: showLatest,
                  posterHeight: size.height),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens the reader at a saved position (continue row, history). An entry
/// without a chapter opens the detail instead. Through the chapter gate, as
/// every chapter open is (see openMangaReader).
void resumeMangaEntry(MangaContinueEntry e) {
  if (e.chapterId.isEmpty) {
    openMangaDetail(e.slug, title: e.title, thumbnail: e.thumbnail);
    return;
  }
  // A finished chapter reopens at its first page rather than its last.
  final finished = e.totalPages > 0 && e.page >= e.totalPages - 1;
  openMangaReader(
    chapterId: e.chapterId,
    title: e.title,
    chapterTitle: e.chapterNumber.isEmpty ? '' : 'Chapter ${e.chapterNumber}',
    slug: e.slug,
    pageIndex: finished ? 0 : e.page,
    thumbnail: e.thumbnail,
  );
}

/// A "Continue reading" card: cover with a progress bar, title, position.
class MangaContinueCard extends StatelessWidget {
  final MangaContinueEntry e;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const MangaContinueCard(
      {super.key, required this.e, required this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MangaCover(url: e.thumbnail),
                  // Over the cover: black scrims and white on them.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: e.fraction,
                      minHeight: 3,
                      color: AppColors.brand,
                      backgroundColor: Colors.black54,
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                          color: Colors.black54, shape: BoxShape.circle),
                      child: const Icon(Icons.play_arrow_rounded,
                          size: 16, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(e.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text)),
          Text(e.positionLabel,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: kCaptionStyle),
        ],
      ),
    );
  }
}

// ---- paged lists -------------------------------------------------------------

/// Infinite-scroll pager. Stops on `hasNextPage == false`, on an empty page,
/// or on a page that adds nothing new (a server repeating its last page).
/// A null page from [fetch] means "unsupported here" (signed out).
///
/// A GetX controller so views can `Obx` its state; it is owned by whoever
/// creates it (a screen controller, or a widget's State that drives its
/// lifecycle with `onStart()` / `onDelete()`). Responses that land after
/// [isClosed] are dropped.
class PagedController<T> extends GetxController {
  final Future<MangaPage<T>?> Function(int page) fetch;
  final String Function(T item) keyOf;
  final int startPage;

  PagedController(this.fetch, {required this.keyOf, this.startPage = 1})
      : nextPage = startPage;

  final items = <T>[].obs;
  final loading = false.obs;
  final hasNext = true.obs;

  /// The last load's failure, cleared when a load starts.
  final error = Rxn<Object>();

  /// The server doesn't have this list (signed out / older build).
  final unsupported = false.obs;

  /// At least one page has come back (or failed).
  final loaded = false.obs;

  int nextPage;

  // Bumped by [clear] so a response from before it is ignored.
  int _generation = 0;

  Future<void> loadMore() async {
    if (loading.value || !hasNext.value || unsupported.value || isClosed) {
      return;
    }
    final gen = _generation;
    final page = nextPage;
    loading.value = true;
    error.value = null;
    try {
      final result = await fetch(page);
      if (isClosed || gen != _generation) return;
      if (result == null) {
        unsupported.value = true;
        hasNext.value = false;
        return;
      }
      final seen = {for (final i in items) keyOf(i)};
      final fresh = [
        for (final i in result.items)
          if (seen.add(keyOf(i))) i,
      ];
      items.addAll(fresh);
      nextPage = page + 1;
      hasNext.value = result.hasNextPage && fresh.isNotEmpty;
    } catch (e) {
      if (isClosed || gen != _generation) return;
      error.value = e;
    } finally {
      if (!isClosed && gen == _generation) {
        loading.value = false;
        loaded.value = true;
      }
    }
  }

  /// Drop items locally (e.g. after deleting one server-side).
  void remove(bool Function(T item) test) => items.removeWhere(test);

  /// Back to before the first page, without loading it.
  void clear() {
    _generation++;
    items.clear();
    nextPage = startPage;
    loading.value = false;
    hasNext.value = true;
    error.value = null;
    unsupported.value = false;
    loaded.value = false;
  }

  /// [clear], then load the first page again.
  Future<void> reset() async {
    clear();
    await loadMore();
  }
}

// LoadMoreListener and PagedFooter moved to widget/ui/paged_list.dart; the
// export at the top of this file keeps them importable from here.

/// The side padding of a manga grid that does not sit in a page that already
/// has the gutter, and of the skeletons: 16 on a phone however it is held,
/// the page gutter on a tablet.
double mangaGridGutter(BuildContext context) =>
    context.isTabletUi ? kPageGutterTablet : kPageGutter;

/// Grid of manga posters: ~3 columns on a phone, more on a tablet. It sizes
/// by tile width, so a wider pane gains columns by itself.
///
/// Inside [KiroScope] each row is exactly a 3:4 poster and its two caption
/// lines ([KiroPosterGridDelegate]), with no fewer than 3 columns.
SliverGridDelegate mangaGridDelegate(BuildContext context) {
  final maxTile = context.isTabletLayout ? 170.0 : 140.0;
  if (KiroScope.of(context)) {
    return KiroPosterGridDelegate(
        maxTile: maxTile, captionHeight: kiroPosterCaptionHeight(context));
  }
  return SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: maxTile,
    childAspectRatio: 0.52,
    mainAxisSpacing: 14,
    crossAxisSpacing: 12,
  );
}

// ---- states --------------------------------------------------------------------

/// Centered icon + title (+ body) for an empty list. Delegates to the shared
/// [EmptyState].
class MangaEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  const MangaEmptyState(
      {super.key, required this.icon, required this.title, this.body});

  @override
  Widget build(BuildContext context) =>
      EmptyState(icon: icon, title: title, body: body);
}

/// A failure with a retry button.
class MangaErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const MangaErrorRetry(
      {super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    // Inside the redesign: its error card, Retry as the primary button.
    if (KiroScope.of(context)) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(pageGutter(context)),
          child: ContentWidthLimit(
            child: KiroHomeError(
                title: message.endsWith('.')
                    ? message.substring(0, message.length - 1)
                    : message,
                onRetry: onRetry),
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 44, color: AppColors.textFaint),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textMuted)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.action,
                  foregroundColor: AppColors.onAction),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shimmering placeholder grid while the first page loads.
class MangaGridSkeleton extends StatelessWidget {
  const MangaGridSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final side = mangaGridGutter(context);
    // Inside the redesign: its still blocks, in the grid's own cells.
    if (KiroScope.of(context)) {
      return GridView.builder(
        key: const ValueKey('manga-grid-skeleton'),
        // Sized by its rows: it may stand in a scroll view's box.
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, 16, side, 16),
        gridDelegate: mangaGridDelegate(context),
        itemCount: 9,
        itemBuilder: (_, __) => const KiroPosterSkeleton(),
      );
    }
    return Shimmer.fromColors(
      baseColor: AppColors.surface,
      highlightColor: AppColors.surfaceElevated,
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        // Where the grid it stands in for will be.
        padding: EdgeInsets.fromLTRB(side, 16, side, 16),
        gridDelegate: mangaGridDelegate(context),
        itemCount: 9,
        itemBuilder: (_, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(height: 12, width: 90, color: AppColors.surface),
          ],
        ),
      ),
    );
  }
}

/// Placeholder for a rail while it loads.
class MangaRailSkeleton extends StatelessWidget {
  const MangaRailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final size = posterSize(context);
    return Shimmer.fromColors(
      baseColor: AppColors.surface,
      highlightColor: AppColors.surfaceElevated,
      child: Padding(
        padding: EdgeInsets.fromLTRB(mangaGridGutter(context), 18, 0, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: 120, height: 16, color: AppColors.surface),
            const SizedBox(height: 12),
            SizedBox(
              height: size.height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 5,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, __) => Container(
                  width: size.width,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
