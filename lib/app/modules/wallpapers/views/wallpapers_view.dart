import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpaper_tile.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/widget/ui/paged_list.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart' show kPosterGap;
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The Wallpapers tab: a filter row, and under it a masonry of thumbnails,
/// more as it is scrolled.
///
/// A first load with nothing to show is a still skeleton. Every other state
/// (the grid, nothing there, a failed load) sits inside one pull to refresh,
/// so a tab that once got an empty or failed answer can always be pulled.
/// `Retry` goes through the same refresher, so a tap shows the spinner a
/// pull shows, and a tap while a load is out asks for nothing more. This is
/// the News tab's arrangement (`NewsView`), with a grid in the list's place.
class WallpapersView extends StatefulWidget {
  const WallpapersView({super.key, this.embedded = false, this.onOpen});

  /// True inside the home shell, whose bottom bar is drawn over the page: a
  /// tab root has no back arrow and its grid clears the bar.
  final bool embedded;

  /// What a tap on a tile does. By default it opens the preview.
  final void Function(Wallpaper w)? onOpen;

  @override
  State<WallpapersView> createState() => _WallpapersViewState();
}

class _WallpapersViewState extends State<WallpapersView> {
  var _refresher = GlobalKey<RefreshIndicatorState>();

  /// True from the moment [_refresher] finishes a refresh until it starts the
  /// next: its spinner is shrinking away, or has gone. It cannot be asked
  /// which.
  bool _refresherSpent = false;

  /// Holds the message (failed, or nothing there) across a change of
  /// [_refresher]: it is moved under the new one as it is, so where it was
  /// scrolled to, and the `Retry` under the finger, stay put.
  final _messageKey = GlobalKey();

  bool get embedded => widget.embedded;

  // Looked up on each use, as `GetView` does: the binding makes the
  // controller on the first visit and again after it has been deleted.
  WallpapersController get controller => Get.find<WallpapersController>();

  /// What the refresher runs, for a pull and for `Retry` alike.
  Future<void> _refresh() async {
    _refresherSpent = false;
    try {
      await controller.reload();
    } finally {
      _refresherSpent = true;
    }
  }

  /// `Retry` on a message. The refresher draws its spinner and then calls
  /// [_refresh]; while it is already doing that this does nothing, so a row
  /// of taps on a slow connection is still one request.
  ///
  /// A refresher that has finished a refresh is replaced by a new one first:
  /// for the 200 ms its spinner takes to shrink away, `show()` on the old one
  /// would send the request under a spinner that goes on shrinking to nothing
  /// (see `NewsView`). [_messageKey] carries the message over to the new
  /// refresher, so nothing on screen is built again.
  void _retry() {
    if (!_refresherSpent) {
      _refresher.currentState?.show();
      return;
    }
    setState(() {
      _refresher = GlobalKey<RefreshIndicatorState>();
      _refresherSpent = false;
    });
    // The new refresher exists after this frame. A second tap before then
    // finds none and does nothing.
    final fresh = _refresher;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => fresh.currentState?.show());
  }

  /// Asks for the next page when the grid nears its end.
  ///
  /// A masonry only knows how long it is once its tiles are laid out, so the
  /// end of the grid can move during layout; the scroll position then starts
  /// to settle from inside layout, and its notification reaches here in the
  /// middle of a frame. Loading changes what the page shows, which a frame
  /// that is being drawn cannot take, so from there the call waits for the
  /// frame to end.
  void _loadMore() {
    final feed = controller.feed;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      feed.loadMore();
      return;
    }
    scheduler.addPostFrameCallback((_) {
      if (mounted) feed.loadMore();
    });
  }

  void _open(Wallpaper w) {
    final open = widget.onOpen;
    if (open != null) {
      open(w);
    } else {
      Get.toNamed(Routes.WALLPAPER_PREVIEW, arguments: w);
    }
  }

  @override
  Widget build(BuildContext context) {
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(
            title: 'Wallpapers', showBack: embedded ? false : null),
        body: Column(
          children: [
            _filters(context),
            Expanded(child: Obx(_body)),
          ],
        ),
      ),
    );
  }

  /// `All`, `Images`, `Live`. It scrolls sideways, so large text on a narrow
  /// phone moves the last pill off the edge instead of overflowing.
  Widget _filters(BuildContext context) {
    return SizedBox(
      key: const ValueKey('wallpaper-filters'),
      height: 52,
      child: Obx(() {
        final selected = controller.filter.value;
        return ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pageGutter(context)),
          itemCount: WallpaperFilter.values.length,
          separatorBuilder: (_, __) => const SizedBox(width: kPosterGap),
          itemBuilder: (context, index) {
            final f = WallpaperFilter.values[index];
            void choose() => controller.setFilter(f);
            // The pill's own target is 44 tall. This one is the row's 52,
            // and takes the taps that land just above or below the pill;
            // the pill still speaks for itself to a screen reader.
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: choose,
              child: Center(
                child: KiroPill(
                  label: f.label,
                  filled: true,
                  selected: f == selected,
                  onTap: choose,
                ),
              ),
            );
          },
        );
      }),
    );
  }

  Widget _body() {
    final feed = controller.feed;
    final filter = controller.filter.value;
    // A copy without the hidden ones: the builders below run lazily, after
    // this build. The states are decided on it, not on the feed, so a page
    // whose every wallpaper has been hidden is a message and not a blank.
    final items = controller.visible;
    final loaded = feed.loaded.value;
    final failed = feed.failed.value;
    if (items.isEmpty && !loaded) return const WallpaperGridSkeleton();
    final Widget child;
    if (items.isEmpty && failed) {
      child = _message(const ValueKey('wallpapers-error'),
          icon: Icons.wifi_off_rounded,
          title: 'Couldn’t load wallpapers',
          body: 'Check your connection and try again.');
    } else if (items.isEmpty) {
      child = _message(const ValueKey('wallpapers-empty'),
          icon: Icons.image_outlined,
          title: filter == WallpaperFilter.live
              ? 'No live wallpapers yet'
              : 'No wallpapers yet',
          body: 'New wallpapers show up here as they are added.');
    } else {
      child = _grid(
        filter: filter,
        items: items,
        retryToken: feed.reloads.value,
      );
    }
    return RefreshIndicator(
      key: _refresher,
      color: KiroTokens.primary,
      backgroundColor: KiroTokens.surfaceContainer,
      onRefresh: _refresh,
      child: child,
    );
  }

  /// A message that fills the page and can still be pulled.
  ///
  /// In the shell the page runs on under the bottom bar, so the message is
  /// laid out in what the bar leaves: centred there, and scrolling clear of
  /// the bar when the window is too short for it (a phone on its side).
  Widget _message(Key key,
      {required IconData icon, required String title, required String body}) {
    return KeyedSubtree(
      key: _messageKey,
      child: CustomScrollView(
        key: key,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Builder(
              builder: (context) => Padding(
                padding: EdgeInsets.only(
                    bottom: embedded ? bottomNavClearance(context) : 0),
                child: KiroEmptyState(
                  icon: icon,
                  title: title,
                  body: body,
                  actionLabel: 'Retry',
                  onAction: _retry,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _grid({
    required WallpaperFilter filter,
    required List<Wallpaper> items,
    required int retryToken,
  }) {
    final feed = controller.feed;
    // Keyed by filter: another filter's list is another scroll view, which
    // starts at its top. (`All` can replace `Live` in one frame, from its
    // cache, with no skeleton in between to do that.)
    return KeyedSubtree(
      key: ValueKey<WallpaperFilter>(filter),
      child: LoadMoreListener(
        onLoadMore: _loadMore,
        // The columns come from the width the page is given, not from the
        // window: in the shell the page is narrower by the rail. It is
        // measured here, outside the scroll view, where it only changes
        // when the page is resized or turned. Measured inside (a sliver's
        // constraints carry the scroll offset) the grid was made again on
        // every frame of a scroll, and with it every tile already built.
        child: LayoutBuilder(builder: (context, box) {
          final gutter = pageGutter(context);
          return CustomScrollView(
            key: const ValueKey('wallpaper-grid'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                // Lazy: only the tiles near the viewport are built.
                sliver: SliverMasonryGrid.count(
                  crossAxisCount:
                      wallpaperColumns(context, box.maxWidth - 2 * gutter),
                  mainAxisSpacing: kWallpaperGap,
                  crossAxisSpacing: kWallpaperGap,
                  childCount: items.length,
                  itemBuilder: (context, index) {
                    final w = items[index];
                    return AspectRatio(
                      key: ValueKey<String>(w.id),
                      aspectRatio: wallpaperTileAspect(w),
                      child: RepaintBoundary(
                        child: WallpaperTile(
                          wallpaper: w,
                          onTap: () => _open(w),
                          retryToken: retryToken,
                        ),
                      ),
                    );
                  },
                ),
              ),
              // Its own Obx: a page being asked for changes the footer and
              // nothing else. Read by the page, the two flags built every
              // tile on screen again as each request went out.
              SliverToBoxAdapter(
                child: Obx(() => PagedFooter(
                      loading: feed.loadingMore.value,
                      error: feed.moreError.value,
                      onRetry: feed.retryMore,
                    )),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  key: const ValueKey('wallpapers-bottom-spacer'),
                  height: embedded ? bottomNavClearance(context) + 16 : 16,
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}
