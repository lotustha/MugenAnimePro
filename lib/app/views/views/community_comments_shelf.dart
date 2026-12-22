import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../data/api_service_provider.dart';
import '../../data/comment_service.dart';
import '../../data/rating_service.dart';
import '../../model/full_anime_detail.dart';
import '../../model/season.dart';
import '../../routes/app_pages.dart';
import 'app_notice.dart';
import '../../model/small_anime_detail.dart';
import '../../modules/AnimeDetail/bindings/anime_detail_binding.dart';
import '../../modules/AnimeDetail/views/anime_detail_view.dart';
import '../../utils/adult_lock.dart';
import '../../utils/adult_mode.dart';
import '../../utils/responsive.dart';
import '../../../theme/app_color.dart';
import 'adult_lock_guard.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

// The accent is kept for the one thing here that is progress: the spinner
// while an episode opens.
const _accent = AppColors.brand;

/// Test seam: where a card's episode opens.
@visibleForTesting
void Function(List<dynamic> arguments)? commentsShelfWatchOverride;

/// What people are saying across the whole catalogue, on the home screen.
///
/// A horizontal shelf rather than a vertical feed: home is a stack of poster
/// rows, and a column of text blocks in the middle of it would stop the page
/// dead. Each card is one title plus the newest few things said about it, so
/// the row reads as "these are the conversations happening now" rather than as
/// a list of disconnected remarks.
///
/// Absent entirely when there is nothing to show. An empty "Comments" heading
/// advertises a dead community, which is worse than not mentioning one.
class CommunityCommentsShelf extends StatefulWidget {
  const CommunityCommentsShelf({super.key});

  @override
  State<CommunityCommentsShelf> createState() => _CommunityCommentsShelfState();
}

class _CommunityCommentsShelfState extends State<CommunityCommentsShelf> {
  List<CommentFeedItem> _items = const [];

  /// Identifies the newest load; an older one that answers late is dropped
  /// (the mode was flipped again meanwhile).
  int _loadId = 0;

  Worker? _adultModeWorker;

  @override
  void initState() {
    super.initState();
    _load();
    // The backend leaves 18+ titles out of this feed unless 18+ mode is on,
    // so the feed is asked for again whenever the mode changes.
    final mode = AdultMode.loaded;
    if (mode != null) {
      _adultModeWorker = ever<bool>(mode.enabled, _onAdultMode);
    }
  }

  @override
  void dispose() {
    _adultModeWorker?.dispose();
    super.dispose();
  }

  void _onAdultMode(bool on) {
    if (!mounted) return;
    // Turned off: what is known to be 18+ leaves the shelf now, not when
    // the new feed arrives.
    if (!on) setState(() => _items = _withoutLocked(_items));
    _load();
  }

  /// [items] without the titles that are closed to this viewer.
  List<CommentFeedItem> _withoutLocked(List<CommentFeedItem> items) => [
        for (final item in items)
          if (!adultTitleLocked(path: item.detailUrl)) item,
      ];

  Future<void> _load() async {
    if (!Get.isRegistered<CommentService>()) return;
    final id = ++_loadId;
    final items = await Get.find<CommentService>().recent(limit: 12);
    if (!mounted || id != _loadId) return;
    setState(() => _items = _withoutLocked(items));
  }

  SmallAnimeDetail _asAnimeDetail(CommentFeedItem item) => SmallAnimeDetail(
        title: item.title,
        imageUrl: item.imageUrl,
        detailUrl: item.detailUrl,
        subCount: 0,
      );

  void _openDetail(CommentFeedItem item) {
    Get.to(
      () => const AnimeDetailView(),
      binding: AnimeDetailBinding(),
      arguments: _asAnimeDetail(item),
    );
  }

  /// Where a card goes when tapped.
  ///
  /// A comment about a specific episode opens the player on that episode; a
  /// comment about the title opens its detail page. The newest comment decides,
  /// since that is the one whose text is on the card.
  ///
  /// The player needs the season list, which the feed does not carry, so this
  /// has to fetch the title's details first -- hence the blocking spinner. It
  /// falls back to the detail page rather than failing, because an episode can
  /// have moved since the comment was written.
  Future<void> _open(CommentFeedItem item) async {
    final ref = item.comments.first.episodeRef;
    if (ref == null || !Get.isRegistered<ApiServiceProvider>()) {
      _openDetail(item);
      return;
    }
    // An episode comment goes straight to the player, so the 18+ lock is
    // asked here: a title already known to be 18+ is refused before its
    // details are fetched.
    if (adultTitleLocked(path: item.detailUrl)) {
      showAdultLockedNotice(onUnlocked: () => _open(item));
      return;
    }

    Get.dialog(
      const Center(child: CircularProgressIndicator(color: _accent)),
      barrierDismissible: false,
    );
    List<dynamic>? detail;
    try {
      detail = await Get.find<ApiServiceProvider>()
          .getHiAnimeDetails(item.detailUrl) as List<dynamic>;
    } catch (_) {
      detail = null;
    }
    if (Get.isDialogOpen ?? false) Get.back();
    if (!mounted) return;

    final anime =
        detail != null && detail.isNotEmpty ? detail[0] as Anime? : null;
    final seasons = detail != null && detail.length > 1
        ? (detail[1] as List).whereType<Season>().toList()
        : const <Season>[];
    if (anime == null || seasons.isEmpty) {
      // No playable seasons: the detail page can still say something useful.
      AppNotice.show(
          title: 'Not available',
          message: 'Could not open that episode. Showing the title instead.');
      _openDetail(item);
      return;
    }

    anime.seasonList = seasons.map((s) => s as Season?).toList();
    // The details that just came in may be the first to say it is 18+.
    if (adultTitleLocked(isAdult: anime.isAdult, path: item.detailUrl)) {
      showAdultLockedNotice(onUnlocked: () => _open(item));
      return;
    }
    final arguments = <dynamic>[
      _asAnimeDetail(item),
      anime,
      item.comments.first.targetId,
    ];
    final navigate = commentsShelfWatchOverride;
    if (navigate != null) return navigate(arguments);
    Get.toNamed(Routes.WATCH_ANIME, arguments: arguments);
  }

  /// Where the shelf starts: the page gutter on a tablet, in line with the
  /// poster shelves around it. A phone keeps what it had, by its window.
  double _gutter(BuildContext context) {
    if (context.isTabletUi) return kPageGutterTablet;
    return context.isTabletLayout ? context.pagePadding.left : kPageGutter;
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final gutter = _gutter(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: 6, left: gutter),
          child: const SectionHeader(title: 'People are talking'),
        ),
        SizedBox(
          // Fixed: the cards hold a variable number of comment lines, and left
          // to themselves the row would be as tall as its wordiest card.
          //
          // 142, not 168: most titles carry one comment, and the taller card
          // left an obvious band of dead space under it. This is the height two
          // comment lines actually need.
          height: 142,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.only(left: gutter, right: 8),
            itemCount: _items.length,
            itemBuilder: (_, i) => _FeedCard(
              item: _items[i],
              onTap: () => _open(_items[i]),
            ),
          ),
        ),
      ],
    );
  }
}

class _FeedCard extends StatelessWidget {
  final CommentFeedItem item;
  final VoidCallback onTap;

  const _FeedCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            width: 252,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: CachedNetworkImage(
                        imageUrl: item.imageUrl,
                        width: 38,
                        height: 54,
                        fit: BoxFit.cover,
                        // Decode cap matches the slot: this is a thumbnail
                        // beside two lines of text, not artwork.
                        memCacheWidth: 120,
                        errorWidget: (_, __, ___) => Container(
                          width: 38,
                          height: 54,
                          color: AppColors.surfaceElevated,
                          child: const Icon(Icons.movie_outlined,
                              size: 16, color: AppColors.textFaint),
                        ),
                        placeholder: (_, __) => Container(
                            width: 38,
                            height: 54,
                            color: AppColors.surfaceElevated),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          // Rating and comment count share one line. A second
                          // row would undo the height this card just saved, and
                          // the two numbers answer the same question anyway:
                          // is this worth opening.
                          Row(
                            children: [
                              if (shouldShowAverage(item.ratingCount)) ...[
                                const Icon(Icons.star_rounded,
                                    color: AppColors.gold, size: 13),
                                const SizedBox(width: 2),
                                Text(
                                  item.ratingAverage.toStringAsFixed(1),
                                  style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600),
                                ),
                                const Text(' · ',
                                    style: TextStyle(
                                        color: AppColors.textFaint,
                                        fontSize: 11)),
                              ],
                              Text(
                                item.total == 1
                                    ? '1 comment'
                                    : '${item.total} comments',
                                style: const TextStyle(
                                    color: AppColors.textFaint, fontSize: 11),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Two at most: a third line makes the card taller than the row
                // and the shelf starts scrolling vertically inside itself.
                for (final c in item.comments.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        children: [
                          // Which episode this was said about, when it was said
                          // about one. Without it a remark like "that fight was
                          // insane" on a 300-episode show says nothing.
                          if (c.episodeRef != null)
                            TextSpan(
                              text: 'Ep ${c.episodeRef!.episode}  ',
                              style: const TextStyle(
                                  color: AppColors.textFaint,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600),
                            ),
                          TextSpan(
                            text: '${c.displayName}  ',
                            style: const TextStyle(
                                color: AppColors.text,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600),
                          ),
                          TextSpan(
                            text: c.body,
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
