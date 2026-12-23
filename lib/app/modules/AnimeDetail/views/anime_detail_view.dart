import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_episodes.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_header.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_overview.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_reviews.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart'
    show WatchOpenIntent;
import 'package:suraj_anime/app/modules/settings/bindings/settings_binding.dart';
import 'package:suraj_anime/app/modules/settings/views/settings_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/ad_free_window.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/latestEpisodeContainer.dart'
    show replaceAnimeDetail;
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/kiro/kiro_fade_swap.dart';

/// Test seams: the routes this page opens.
@visibleForTesting
Future<void> Function(List<dynamic> arguments)? detailWatchNavigateOverride;
@visibleForTesting
VoidCallback? detailOpenDownloadsOverride;
@visibleForTesting
VoidCallback? detailOpenCommentsOverride;
@visibleForTesting
ValueChanged<DetailCommentsIntent>? detailShowThreadOverride;
@visibleForTesting
ValueChanged<SmallAnimeDetail>? detailOpenRelatedOverride;
@visibleForTesting
VoidCallback? detailOpenAdultSettingsOverride;

/// The anime detail page of the Kiro redesign ("Kiro — Naruto Shippuden
/// (Compact)"): a sticky header, the split summary card with its action row,
/// then Overview, Episodes and Reviews behind a segmented control.
///
/// One scroll view whatever the section: the header card scrolls away, and
/// each section is its own slivers, so a long season's rows and a page of
/// comments are built only as they come into view.
class AnimeDetailView extends StatefulWidget {
  const AnimeDetailView({super.key});

  /// The tabs, for tests.
  static const tabsKey = ValueKey('detail-tabs');

  /// The adult-content banner, for tests.
  static const adultBannerKey = ValueKey('detail-adult-banner');

  /// The panel a locked 18+ title shows in place of its sections, for tests.
  static const lockedPanelKey = ValueKey('detail-adult-locked');

  @override
  State<AnimeDetailView> createState() => _AnimeDetailViewState();
}

class _AnimeDetailViewState extends State<AnimeDetailView> {
  final _tabsAnchor = GlobalKey();

  /// "See all" on "More like this" was tapped: every title, not one row.
  bool _allRelated = false;

  AnimeDetailController get c => Get.find<AnimeDetailController>();

  /// The detail controller that exists right now, or null. Unlike [c] this
  /// never builds one.
  ///
  /// The binding registers the controller so that it is rebuilt on demand:
  /// deleting it (swapping this page for another title's, "More like this")
  /// leaves its registration behind, and the next `Get.find` builds a new
  /// controller on the spot, from whatever route is on top by then. Code
  /// that runs as this page goes away (its dispose, a late callback) must
  /// not be what does that: the controller it would build belongs to no
  /// page, reads another route's arguments and sends the app home.
  AnimeDetailController? get _existing =>
      Get.isRegistered<AnimeDetailController>() &&
              !Get.isPrepared<AnimeDetailController>()
          ? c
          : null;

  Worker? _threadWorker;

  /// The route this page sits in, handed over by [OwnRoute]; null until the
  /// first build.
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    final controller = c;
    // A thread asked for by a reply notification, or by a tap that came
    // before the details: the controller says when it may open (never for a
    // locked title), this page shows it. Decided before the page was built,
    // it is shown after the first frame.
    _threadWorker = ever<DetailCommentsIntent?>(
        controller.commentsToOpen, (_) => _showRequestedThread());
    // The thread this page was pushed for is in its own route arguments. A
    // page pushed while another detail page is open shares that page's
    // controller, which never saw these arguments, so it is handed over
    // here; a controller built for this page already has it and ignores a
    // second copy.
    final args = Get.arguments;
    final asked = args is AnimeDetailArguments ? args.openComments : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = mounted ? _existing : null;
      if (controller == null) return;
      if (asked != null) {
        controller.openCommentsWhenAllowed(asked,
            of: (args as AnimeDetailArguments).anime, page: this);
      }
      _showRequestedThread();
    });
  }

  @override
  void dispose() {
    _threadWorker?.dispose();
    // A thread this page asked for and never showed goes with it. Only on a
    // controller that is still there: one already deleted took it along.
    final controller = _existing;
    if (controller != null &&
        identical(controller.commentsToOpen.value?.page, this)) {
      controller.commentsToOpen.value = null;
    }
    super.dispose();
  }

  /// The page's route, and each change in its standing. Back on top with a
  /// thread still waiting (it was released while another page covered this
  /// one), the thread opens now.
  void _onRoute(ModalRoute<dynamic>? route) {
    _route = route;
    if (route != null && !route.isCurrent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showRequestedThread());
  }

  /// Whether another page covers this one. A sheet or a dialog of this page
  /// does not: the page is still the one on screen under it, and a reply
  /// tapped there (the usual place, with the comments open) is handed to
  /// this page for exactly that reason. Held back, its thread would open by
  /// itself when the viewer closed what they were reading.
  ///
  /// GetX names the top page as its current route whatever is drawn over
  /// that page; a page pushed without a name counts as covered.
  bool get _underAnotherPage {
    final route = _route;
    if (route == null || route.isCurrent) return false;
    return Get.currentRoute != route.settings.name;
  }

  /// Opens the thread the controller released, once, over this page and
  /// only while it is the page on screen. A thread another page asked for
  /// is left for that page; one released while another page covers this one
  /// stays until this page is back on top ([_onRoute]).
  void _showRequestedThread() {
    final controller = mounted ? _existing : null;
    if (controller == null) return;
    final intent = controller.commentsToOpen.value;
    if (intent == null) return;
    if (intent.page != null && !identical(intent.page, this)) return;
    if (_underAnotherPage) return;
    controller.commentsToOpen.value = null;
    final show = detailShowThreadOverride;
    if (show != null) return show(intent);
    // The sheet talks to the comment service the moment it builds; a push
    // can land before that is registered.
    if (!Get.isRegistered<CommentService>()) return;
    unawaited(CommentsSheet.show(
      context,
      targetType: intent.targetType,
      targetId: intent.targetId,
      title: intent.title,
      titlePath: intent.titlePath ?? controller.anime.value.detailUrl,
    ).then((_) {
      // They may have added the newest comment themselves.
      if (mounted) _existing?.loadComments();
    }));
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  void _selectTab(DetailTab tab) {
    c.selectTab(tab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealTabs());
  }

  /// Puts the tabs at the top when the page was scrolled past them, so a
  /// new section starts at its beginning rather than mid-way.
  void _revealTabs() {
    if (!mounted) return;
    final ro = _tabsAnchor.currentContext?.findRenderObject();
    final sc = c.scrollController;
    if (ro == null || !sc.hasClients) return;
    final viewport = RenderAbstractViewport.maybeOf(ro);
    if (viewport == null) return;
    final target = viewport.getOffsetToReveal(ro, 0).offset;
    if (sc.offset > target) {
      sc.jumpTo(target.clamp(0.0, sc.position.maxScrollExtent));
    }
  }

  /// Opens the watch page on [episode] (or where it resumes when null);
  /// [download] asks it to start that episode's download once it plays.
  /// Every unlock, ad and VIP rule is the watch page's own, unchanged.
  Future<void> _openWatch(Episode? episode, {bool download = false}) async {
    if (_closedByAdultLock()) return;
    if (OfflineModeService.noNetwork) {
      OfflineModeService.needsInternet(download
          ? 'Connect to the internet to download this episode.'
          : 'Connect to the internet to watch this.');
      return;
    }
    final main = c.animeDetails.value;
    main.seasonList = c.seasonList.map((s) => s as Season?).toList();
    final link = episode?.episodeLink ?? '';
    final args = <dynamic>[
      c.anime.value,
      main,
      if (link.isNotEmpty) link,
      if (link.isNotEmpty && download) WatchOpenIntent.download,
    ];
    final navigate = detailWatchNavigateOverride;
    if (navigate != null) {
      await navigate(args);
    } else {
      await Get.toNamed(Routes.WATCH_ANIME, arguments: args);
    }
    // Episodes are watched over there: the ticks and the Resume label follow.
    if (mounted) _existing?.refreshWatched();
  }

  void _openDownloads() {
    final open = detailOpenDownloadsOverride;
    if (open != null) return open();
    Get.toNamed(Routes.DOWNLOADS);
  }

  /// A locked 18+ title shows nothing that leads to an episode, a download
  /// or a comment, so no tap should get here while it is locked. If one does
  /// (a screen reader's action on a row that is on its way out), it is
  /// answered with the unlock prompt, never with what it asked for.
  bool _closedByAdultLock() {
    if (!c.locked) return false;
    unawaited(requestAdultModeOn(context));
    return true;
  }

  /// With 18+ mode off, a title's comments are not asked for before its
  /// details have said it is not 18+. A tap on the comment row or the
  /// Reviews button in that window is not answered with the thread on a
  /// guess:
  ///
  ///  * details still loading: the thread opens by itself the moment they
  ///    answer (and not at all if the title turns out locked);
  ///  * details failed: the viewer is told, with Retry.
  ///
  /// True when the tap was dealt with here.
  bool _commentsNotYetOpen() {
    final controller = c;
    if (controller.commentsMayOpen) return false;
    final id = controller.targetId;
    if (id.isEmpty) return true;
    if (controller.isLoadingDetails.value) {
      controller.openCommentsWhenAllowed(
        DetailCommentsIntent(
          targetType: 'anime',
          targetId: id,
          title: controller.anime.value.title,
        ),
        page: this,
      );
      return true;
    }
    if (OfflineModeService.noNetwork) {
      OfflineModeService.needsInternet(
          'Connect to the internet to read comments.');
      return true;
    }
    AppNotice.show(
      title: "Couldn't load this title",
      message: 'Try again to open its comments.',
      icon: Icons.cloud_off_rounded,
      actionLabel: 'Retry',
      onAction: controller.retry,
    );
    return true;
  }

  void _onEpisodeDownload(Episode ep, DownloadItem? item) {
    if (_closedByAdultLock()) return;
    switch (item?.status) {
      case DownloadStatus.done:
      case DownloadStatus.queued:
      case DownloadStatus.fetching:
      case DownloadStatus.downloading:
        _openDownloads();
      case DownloadStatus.paused:
      case DownloadStatus.failed:
        if (OfflineModeService.noNetwork) {
          OfflineModeService.needsInternet(
              'Connect to the internet to finish this download.');
          return;
        }
        Get.find<DownloadService>().resume(item!.key);
      case null:
        _openWatch(ep, download: true);
    }
  }

  Future<void> _openComments() async {
    if (_closedByAdultLock()) return;
    if (_commentsNotYetOpen()) return;
    final open = detailOpenCommentsOverride;
    if (open != null) return open();
    if (OfflineModeService.noNetwork) {
      OfflineModeService.needsInternet(
          'Connect to the internet to read comments.');
      return;
    }
    final id = c.targetId;
    if (id.isEmpty) return;
    await CommentsSheet.show(
      context,
      targetType: 'anime',
      targetId: id,
      title: c.anime.value.title,
      titlePath: c.anime.value.detailUrl,
    );
    // They may have added the newest comment themselves.
    if (mounted) _existing?.loadComments();
  }

  void _openRelated(SmallAnimeDetail item) {
    final open = detailOpenRelatedOverride;
    if (open != null) return open(item);
    replaceAnimeDetail(item);
  }

  /// The adult-content banner: Settings, scrolled to the 18+ switch. Pushed
  /// like the profile card pushes it; the binding's lazyPuts are ignored
  /// where the controllers already exist, so nothing is swapped. The banner
  /// follows the flag, so it shows the new mode on the way back.
  void _openAdultSettings() {
    final open = detailOpenAdultSettingsOverride;
    if (open != null) return open();
    Get.to(() => const SettingsView(focusAdultMode: true),
        binding: SettingsBinding());
  }

  void _pickSeason() {
    showKiroSeasonPicker(
      context,
      seasons: c.seasonList.toList(),
      selected: c.selectedSeason.value,
      onPick: c.selectSeason,
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final controller = c;
    // The route is taken by a child, so this page is not rebuilt each time
    // a sheet opens over it.
    return OwnRoute(
      onRoute: _onRoute,
      child: _page(context, controller),
    );
  }

  Widget _page(BuildContext context, AnimeDetailController controller) {
    return Scaffold(
      backgroundColor: KiroTokens.surface,
      appBar: KiroDetailTopBar(
        onBack: () => Get.back(),
        onSearch: () {
          Get.back();
          openHomeSearch();
        },
        bell: Obx(() {
          final on = controller.isNotificationSubscribed.value;
          return KiroIconButton(
            icon: on ? Icons.notifications_active : Icons.notifications_none,
            tooltip: 'Episode notifications',
            toggled: on,
            iconColor: on ? KiroTokens.tertiary : KiroTokens.onSurface,
            onPressed: controller.toggleNotification,
          );
        }),
      ),
      body: LayoutBuilder(builder: (context, box) {
        final side = detailSidePadding(context, box.maxWidth);
        final width = box.maxWidth - side * 2;
        return CustomScrollView(
          controller: controller.scrollController,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, KiroTokens.gutterMd, side, 0),
              sliver: SliverToBoxAdapter(child: _top(controller)),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: Obx(() {
                // An 18+ title with 18+ mode off: one panel stands in for
                // the sections, whatever the controller already holds.
                if (controller.locked) {
                  return _overview(controller, width, locked: true);
                }
                return switch (controller.selectedTab.value) {
                  DetailTab.overview => _overview(controller, width),
                  DetailTab.episodes => _episodes(controller),
                  DetailTab.reviews => _reviews(controller),
                };
              }),
            ),
            SliverToBoxAdapter(
              child:
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 48),
            ),
          ],
        );
      }),
    );
  }

  /// Summary card, actions and tabs.
  Widget _top(AnimeDetailController controller) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Obx(() {
          final anime = controller.animeDetails.value;
          final seasons = controller.seasonList.length;
          return KiroDetailSummary(
            item: controller.anime.value,
            anime: anime,
            seasonCount: seasons,
            loading: controller.isLoadingDetails.value,
            rating: controller.rating.value,
            ratingLoading: controller.ratingLoading.value,
            // Neither for a locked title nor for one whose rating was
            // never asked for (its details failed).
            showRating: !controller.locked && !controller.socialUnknown,
          );
        }),
        const SizedBox(height: KiroTokens.gutterMd),
        Obx(() {
          final loading = controller.isLoadingDetails.value;
          // Locked, the row is My List alone: no Play, no downloads.
          final locked = controller.locked;
          // Read so the label follows the episodes and the watched ticks.
          controller.episodeList.length;
          controller.watchedKeys.length;
          controller.selectedSeason.value;
          return KiroDetailActions(
            title: controller.anime.value.title,
            playLabel: loading ? 'Play' : controller.playLabel,
            showPlay: !locked && (loading || controller.playable),
            showDownload: !locked,
            playLoading: loading,
            onPlay: () => _openWatch(controller.playTarget),
            saved: controller.isFavorite.value,
            onToggleList: controller.toggleFavorite,
            onDownload: () => _selectTab(DetailTab.episodes),
          );
        }),
        // Titles the backend marks adult carry a warning, under the header
        // and above the tabs and episodes.
        Obx(() => controller.adult
            ? Padding(
                padding: const EdgeInsets.only(top: KiroTokens.gutterLg),
                child: AdultTitleBanner(
                  key: AnimeDetailView.adultBannerKey,
                  onTap: _openAdultSettings,
                ),
              )
            : const SizedBox.shrink()),
        const SizedBox(height: KiroTokens.gutterXl),
        Obx(() {
          final total = controller.commentSummary.value.total;
          final selected = controller.selectedTab.value;
          // No count while it loads, nor when it was never asked for.
          final counting =
              controller.commentsLoading.value || controller.socialUnknown;
          // No sections to switch between while locked, and the Reviews
          // label would give the comment count away.
          if (controller.locked) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: KiroTokens.gutterXl),
            child: KiroDetailTabs(
              key: _tabsAnchor,
              selected: selected,
              reviewsLabel:
                  counting ? 'Reviews' : 'Reviews (${detailCount(total)})',
              onSelect: _selectTab,
            ),
          );
        }),
      ],
    );
  }

  // ── Overview ──────────────────────────────────────────────────────────────

  /// [locked] is the page of an 18+ title while 18+ mode is off: the locked
  /// panel first, then only what does not open the title (the synopsis, the
  /// facts, "More like this"). No rating, no comment, no schedule.
  Widget _overview(AnimeDetailController controller, double width,
      {bool locked = false}) {
    final anime = controller.animeDetails.value;
    final loading = controller.isLoadingDetails.value;
    final next = controller.nextReleaseEpisodeDate.value;
    final related = controller.recommendedList.toList(growable: false);
    final cols = trendingColumns(context, width);
    final facts = loading ? const <(String, String)>[] : detailFacts(anime);
    final producers = anime.studio != '' ? anime.producers : const <String>[];
    final shown = _allRelated ? related : related.take(cols).toList();
    final scaler = MediaQuery.textScalerOf(context);
    final tile = (width - (cols - 1) * KiroTokens.gutterMd) / cols;
    final tileHeight = tile * 4 / 3 +
        KiroTokens.gutterXs +
        scaler.scale(15) * 20 / 15 +
        KiroTokens.gutterXs +
        scaler.scale(12) * 16 / 12 +
        1;

    final sections = <Widget>[
      if (controller.loadFailed.value)
        KiroHomeError(
          title: "Couldn't load this title",
          message: 'Check your connection, then try again.',
          onRetry: controller.retry,
        ),
      if (locked) const AdultLockedPanel(key: AnimeDetailView.lockedPanelKey),

      if (loading || anime.synopsis.trim().isNotEmpty)
        KiroFadeSwap(
          ready: !loading,
          animateSize: true,
          placeholder: const KiroSynopsisSkeleton(),
          child: KiroSynopsis(anime.synopsis, key: ValueKey(anime.synopsis)),
        ),
      // Not on a failed page either: the card would read "no comments
      // yet" for a title whose comments were never asked for. Retry, in
      // the card above, brings it back.
      if (!locked && !controller.socialUnknown)
        KiroRateCard(
          title: controller.anime.value.title,
          rating: controller.rating.value,
          onRate: controller.rate,
          latest: controller.commentSummary.value.latest,
          loadingComments: controller.commentsLoading.value,
          onOpenComments: _openComments,
        ),
      if (facts.isNotEmpty || producers.isNotEmpty)
        KiroDetailsCard(facts: facts, producers: producers),
    ];

    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The next episode's schedule arrives after the page: the card
            // opens up instead of pushing everything down in one jump. Its
            // gap travels with it.
            KiroFadeSwap(
              ready: !locked && next.title != null,
              animateSize: true,
              placeholder: const SizedBox(width: double.infinity),
              child: !locked && next.title != null
                  ? Padding(
                      padding:
                          const EdgeInsets.only(bottom: KiroTokens.gutterXl),
                      child: KiroNextEpisodeCard(episode: next),
                    )
                  : const SizedBox.shrink(),
            ),
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: KiroTokens.gutterXl),
              sections[i],
            ],
          ],
        ),
      ),
      if (related.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: kKiroSectionGap),
            child: KiroSectionHeading(
              title: 'More like this',
              onSeeAll: !_allRelated && related.length > cols
                  ? () => setState(() => _allRelated = true)
                  : null,
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: kKiroHeadingGap)),
        SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: KiroTokens.gutterMd,
            mainAxisSpacing: KiroTokens.gutterLg,
            mainAxisExtent: tileHeight,
          ),
          itemCount: shown.length,
          itemBuilder: (context, i) {
            final item = shown[i];
            return KiroPosterTile(
              item: item,
              onTap: () => _openRelated(item),
              subtitle:
                  KiroPosterTile.subtitleText(capitaliseType(item.type ?? '')),
            );
          },
        ),
      ],
    ]);
  }

  // ── Episodes ──────────────────────────────────────────────────────────────

  bool _locked() {
    final adFree = Get.isRegistered<AdsService>() &&
        adFreeWindowActive(
            Get.find<AdsService>().adFreeUntil.value, DateTime.now());
    return !(adFree || viewerIsVip());
  }

  String _languagesOf(Episode ep) {
    final anime = c.animeDetails.value;
    return switch (catalogueOfItem(c.anime.value)) {
      CatalogueId.hindi => 'Hindi',
      CatalogueId.anikoto =>
        anime.dubbedEpisodes >= (ep.order ?? 1 << 30) ? 'Sub / Dub' : 'Sub',
    };
  }

  Widget _episodes(AnimeDetailController controller) {
    final seasons = controller.seasonList;
    final selected = controller.selectedSeason.value;
    final index = selected == null ? -1 : seasons.indexOf(selected);
    final heading = selected == null
        ? 'Episodes'
        : detailSeasonHeading(selected, index < 0 ? 0 : index);
    final loading =
        controller.isLoadingDetails.value || controller.episodesLoading.value;
    final all = controller.episodeList;
    final visible = controller.visibleEpisodes;
    final target = controller.playTarget;
    final showTitle = controller.animeDetails.value.title;
    final duration = controller.animeDetails.value.duration;
    final downloads = Get.isRegistered<DownloadService>()
        ? Get.find<DownloadService>()
        : null;

    final Widget body;
    if (loading) {
      body = SliverList.separated(
        itemCount: 4,
        separatorBuilder: (_, __) =>
            const SizedBox(height: KiroTokens.gutterSm),
        itemBuilder: (_, __) => const KiroEpisodeRowSkeleton(),
      );
    } else if (controller.episodesFailed.value) {
      body = SliverToBoxAdapter(
        child: KiroHomeError(
          title: "Couldn't load episodes",
          message: 'Check your connection, then try again.',
          onRetry: () {
            if (OfflineModeService.noNetwork) {
              OfflineModeService.needsInternet(
                  'Connect to the internet to load the episodes.');
              return;
            }
            controller.loadEpisodes();
          },
        ),
      );
    } else if (visible.isEmpty) {
      body = SliverToBoxAdapter(
        child: KiroDetailCard(
          child: Text(
            all.isEmpty
                ? (controller.playable || controller.loadFailed.value
                    ? 'No episodes here yet.'
                    : 'Nothing to play for this title yet.')
                : 'No episode matches that number.',
            style: KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
          ),
        ),
      );
    } else {
      body = SliverList.separated(
        itemCount: visible.length,
        separatorBuilder: (_, __) =>
            const SizedBox(height: KiroTokens.gutterSm),
        itemBuilder: (context, i) {
          final ep = visible[i];
          final title = detailEpisodeTitle(ep, showTitle: showTitle);
          final watched = controller.isWatched(ep);
          final line = detailEpisodeLine(ep,
              duration: duration,
              languages: _languagesOf(ep),
              watched: watched);
          final current = target != null && identical(ep, target);
          return Obx(() {
            // Always one observable read, even with no download service.
            controller.watchedKeys.length;
            final link = ep.episodeLink ?? '';
            downloads?.items.length;
            final item = link.isEmpty ? null : downloads?.itemFor(link);
            return KiroEpisodeRow(
              title: title,
              line: line,
              current: current,
              locked: _locked(),
              watched: watched,
              download: item,
              onPlay: () => _openWatch(ep),
              onDownload: () => _onEpisodeDownload(ep, item),
            );
          });
        },
      );
    }

    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KiroSeasonHeader(
              heading: heading,
              count: loading ? null : all.length,
              onPick: seasons.length > 1 ? _pickSeason : null,
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            if (!loading && all.length > 1) ...[
              KiroEpisodeTools(
                query: controller.episodeQuery.value,
                onQuery: (v) => controller.episodeQuery.value = v,
                ascending: controller.episodesAscending.value,
                onToggleSort: controller.episodesAscending.toggle,
                showFillerToggle: controller.hasFillers,
                fillerOn: controller.showFiller.value,
                onToggleFiller: controller.showFiller.toggle,
              ),
              const SizedBox(height: KiroTokens.gutterMd),
            ],
          ],
        ),
      ),
      body,
    ]);
  }

  // ── Reviews ───────────────────────────────────────────────────────────────

  Widget _reviews(AnimeDetailController controller) {
    // The details failed, so the rating and the comments were never asked
    // for: Retry, not "Not rated yet" over "Write the first comment".
    if (controller.socialUnknown) {
      return SliverToBoxAdapter(
        child: KiroHomeError(
          title: "Couldn't load this title",
          message: 'Check your connection, then try again.',
          onRetry: controller.retry,
        ),
      );
    }
    final summary = controller.commentSummary.value;
    final comments = controller.comments.toList(growable: false);
    final loadingList = controller.commentListLoading.value && comments.isEmpty;
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KiroReviewSummary(
              rating: controller.rating.value,
              comments: summary.total,
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            KiroButton(
              key: const ValueKey('detail-open-comments'),
              primary: false,
              large: true,
              expand: true,
              icon: Icons.forum_outlined,
              label: summary.total == 0
                  ? 'Write the first comment'
                  : 'Open comments',
              onPressed: _openComments,
            ),
            const SizedBox(height: KiroTokens.gutterSm),
          ],
        ),
      ),
      if (loadingList)
        SliverList.separated(
          itemCount: 3,
          separatorBuilder: (_, __) =>
              const SizedBox(height: KiroTokens.gutterMd),
          itemBuilder: (_, __) => const KiroCommentSkeleton(),
        )
      else
        SliverList.separated(
          itemCount: comments.length,
          separatorBuilder: (_, __) =>
              const SizedBox(height: KiroTokens.gutterMd),
          itemBuilder: (_, i) =>
              KiroCommentCard(comment: comments[i], onTap: _openComments),
        ),
    ]);
  }
}
