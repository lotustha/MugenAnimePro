import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';
import 'package:suraj_anime/app/modules/news/news_format.dart';
import 'package:suraj_anime/app/modules/news/views/news_cards.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/paged_list.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The News tab, in the Kiro mock (docs/design/news-redesign.html): the
/// category chips (when the posts carry categories), the newest post as the
/// lead card, then "Latest updates" as compact cards, more as the list is
/// scrolled.
///
/// A first load with nothing cached is a still skeleton. Every other state
/// (the list, nothing published, a failed load) sits inside one pull to
/// refresh, so a tab that once got an empty or failed answer can always be
/// pulled. `Retry` goes through the same refresher, so a tap shows the
/// spinner a pull shows, and a tap while a load is out asks for nothing more.
class NewsView extends StatefulWidget {
  const NewsView({super.key, this.embedded = false, this.onOpen});

  /// True inside the home shell, whose bottom bar is drawn over the page: a
  /// tab root has no back arrow and its list clears the bar.
  final bool embedded;

  /// What a tap on a story does. By default it opens the article.
  final void Function(Post post)? onOpen;

  @override
  State<NewsView> createState() => _NewsViewState();
}

class _NewsViewState extends State<NewsView> {
  var _refresher = GlobalKey<RefreshIndicatorState>();

  /// True from the moment [_refresher] finishes a refresh until it starts the
  /// next: its spinner is shrinking away, or has gone. It cannot be asked
  /// which.
  bool _refresherSpent = false;

  /// Holds the message (failed, or nothing published) across a change of
  /// [_refresher]: it is moved under the new one as it is, so where it was
  /// scrolled to, and the `Retry` under the finger, stay put.
  final _messageKey = GlobalKey();

  /// The rows of the list, to ask which story is under the top of the page
  /// and to put it back there ([_keepPlace]).
  final _rowsKey = GlobalKey();

  /// Whether the list was last built two to a line. Null before the first.
  bool? _twoColumns;

  bool get embedded => widget.embedded;

  // Looked up on each use, as `GetView` does: the binding makes the
  // controller on the first visit and again after it has been deleted.
  NewsController get controller => Get.find<NewsController>();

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
  /// A refresher that has finished a refresh is replaced by a new one first.
  /// For the 200 ms its spinner takes to shrink away, `show()` on the old one
  /// would send the request under a spinner that goes on shrinking to nothing
  /// and stays there (`show()` only resets it from idle). Only the messages
  /// have a `Retry`, and [_messageKey] carries the message over to the new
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

  /// [fromRow] is a tap on a row, whose picture is a small square: the
  /// article is told its decode bound, to keep that picture under its own
  /// (which flies in from the row) until the full one is decoded.
  void _open(Post post, {bool fromRow = false}) {
    final open = widget.onOpen;
    if (open != null) {
      open(post);
    } else {
      Get.toNamed(Routes.NEWS_DETAIL, arguments: {
        'slug': post.slug,
        'post': post,
        if (fromRow && post.imageUrl.isNotEmpty)
          'thumbHeight':
              newsThumbCacheHeight(MediaQuery.devicePixelRatioOf(context)),
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KiroTokens.surface,
      // As a tab it wears the shell's header (the mock: the Kiro mark and
      // search, as on Home and Manga); opened on its own it has a back bar.
      appBar: embedded
          ? const KiroHomeHeader()
          : const KiroPageAppBar(title: 'News'),
      body: Obx(() {
        final feed = controller.feed;
        if (feed.showSkeleton) return const NewsSkeleton();
        final Widget child;
        if (feed.showError) {
          child = _message(const ValueKey('news-error'),
              icon: Icons.wifi_off_rounded,
              title: 'Couldn’t load news',
              body: 'Check your connection and try again.');
        } else if (feed.showEmpty) {
          child = _message(const ValueKey('news-empty'),
              icon: Icons.article_outlined,
              title: 'No news yet',
              body: 'New stories show up here as they are published.');
        } else {
          final filter = controller.activeFilter;
          // A rare category may need more pages than one scroll asks for.
          if (filter != null) {
            WidgetsBinding.instance
                .addPostFrameCallback((_) => controller.fillFilter());
          }
          child = _list(
            // A copy: the builders below run lazily, after this build.
            posts: controller.visible,
            filters: controller.filters,
            filter: filter,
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
      }),
    );
  }

  /// A message that fills the page and can still be pulled: the home's
  /// error card, with `Retry`.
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
          // The card is at most 480 wide. Its side margins are worked out
          // here rather than by a ConstrainedBox, so the height the sliver
          // measures it at is the height it is laid out at.
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final gutter = pageGutter(context);
              final side = math.max(
                  gutter, (constraints.crossAxisExtent - 480) / 2);
              return SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      side,
                      KiroTokens.gutterMd,
                      side,
                      KiroTokens.gutterMd +
                          (embedded ? bottomNavClearance(context) : 0)),
                  child: Center(
                    child: KiroHomeError(
                      icon: icon,
                      title: title,
                      message: body,
                      onRetry: _retry,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Called as the rows go from one to a line to two ([twoColumns]) or back,
  /// before the new ones are built: a tablet was turned, or its window was
  /// resized across [kNewsTwoColumnMinWidth].
  ///
  /// The scroll position is kept, but its offset is another story in the new
  /// rows (twice as far down the list, or half as far), or past their end.
  /// So the story under the top of the page is read from the old rows and
  /// they are told to put its line back there.
  void _keepPlace({required bool twoColumns}) {
    final rows = _rowsKey.currentContext?.findRenderObject();
    if (rows is! _RenderNewsRows) return;
    final place = rows.place;
    if (place == null) return;
    final index = place.index;
    rows.keep(index == null
        ? place
        // Line n is stories 2n and 2n + 1 of the rows.
        : _Place.child(twoColumns ? index ~/ 2 : index * 2, place.part));
    // It is used up by the layout of this frame. Should that not happen (the
    // list is on its way out), it must not move a later scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) => rows.forget());
  }

  /// The chip row: All, then the categories the posts carry. Absent when
  /// they carry none (the API sends none today).
  Widget _chips(BuildContext context, List<String> filters, String? filter) {
    final gutter = pageGutter(context);
    return SizedBox(
      key: const ValueKey('news-chips'),
      height: kKiroChipRowHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: gutter),
        children: [
          for (final name in <String?>[null, ...filters]) ...[
            KiroChip(
              key: ValueKey('news-chip:${name ?? 'All'}'),
              label: name ?? 'All',
              selected: name == filter,
              onTap: () => controller.setFilter(name),
            ),
            const SizedBox(width: KiroTokens.gutterSm),
          ],
        ],
      ),
    );
  }

  Widget _list({
    required List<Post> posts,
    required List<String> filters,
    required String? filter,
    required int retryToken,
  }) {
    final feed = controller.feed;
    final rows = posts.isEmpty ? 0 : posts.length - 1;
    final now = DateTime.now();

    Widget card(Post post) => NewsRow(
          key: ValueKey<String>(NewsController.keyOf(post)),
          post: post,
          now: now,
          retryToken: retryToken,
          onTap: () => _open(post, fromRow: true),
        );

    // One scroll view whatever the width: a tablet that is turned goes from
    // one column to two (and back) under the same list, at the story it was
    // showing.
    return LayoutBuilder(builder: (context, box) {
      final gutter = pageGutter(context);
      final twoColumns = newsTwoColumns(context, box.maxWidth);
      final was = _twoColumns;
      if (was != null && was != twoColumns) _keepPlace(twoColumns: twoColumns);
      _twoColumns = twoColumns;
      final hasChips = filters.isNotEmpty;
      EdgeInsets inset({double top = 0, double bottom = 0}) =>
          EdgeInsets.fromLTRB(gutter, top, gutter, bottom);
      return LoadMoreListener(
        onLoadMore: feed.loadMore,
        child: CustomScrollView(
          key: const ValueKey('news-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (hasChips)
              SliverToBoxAdapter(
                child: Padding(
                  // The mock's 12 over the 34 dp chips, less the slack of
                  // their 44 dp touch row.
                  padding: const EdgeInsets.only(
                      top: KiroTokens.gutterMd - kKiroChipSlack),
                  child: NewsColumn(
                    twoColumns: twoColumns,
                    child: _chips(context, filters, filter),
                  ),
                ),
              ),
            if (posts.isEmpty)
              SliverToBoxAdapter(
                child: NewsColumn(
                  twoColumns: twoColumns,
                  child: Padding(
                    padding: inset(
                        top: KiroTokens.gutterXl - kKiroChipSlack,
                        bottom: KiroTokens.gutterMd),
                    child: Obx(() => feed.loadingMore.value
                        ? const SizedBox.shrink()
                        : Text(
                            key: const ValueKey('news-filter-empty'),
                            'No ${filter ?? ''} stories yet.',
                            textAlign: TextAlign.center,
                            style: KiroText.bodyMd.copyWith(
                                color: KiroTokens.onSurfaceVariant),
                          )),
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: NewsColumn(
                  twoColumns: twoColumns,
                  child: Padding(
                    // Under the chips, the mock's 24 between sections (less
                    // the chips' slack); without them, its 12 at the top.
                    padding: inset(
                        top: hasChips
                            ? KiroTokens.gutterXl - kKiroChipSlack
                            : KiroTokens.gutterMd),
                    // Keyed by post: when a newer story takes this place it
                    // starts with its own empty picture box, not the last
                    // story's picture.
                    child: NewsHeroCard(
                      key: ValueKey<String>(NewsController.keyOf(posts.first)),
                      post: posts.first,
                      now: now,
                      retryToken: retryToken,
                      sideBySide: twoColumns,
                      onTap: () => _open(posts.first),
                    ),
                  ),
                ),
              ),
            if (rows > 0)
              SliverToBoxAdapter(
                child: NewsColumn(
                  twoColumns: twoColumns,
                  child: Padding(
                    padding: inset(top: kKiroSectionGap, bottom: kKiroHeadingGap),
                    child: KiroSectionHeading(
                      key: const ValueKey('news-latest'),
                      title: 'Latest updates',
                      label: newsDateLabel(now),
                      labelColor: KiroTokens.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            // One sliver for both shapes, so it can carry the place from
            // one to the other ([_keepPlace]).
            _NewsRows(
              key: _rowsKey,
              delegate: twoColumns
                  // Two to a line, read left to right, each line as tall as
                  // its taller story. Still lazy: a line is built as it
                  // nears the screen, and the end of the list asks for more
                  // as before.
                  ? SliverChildBuilderDelegate(
                      childCount: (rows + 1) ~/ 2,
                      (context, index) {
                        final left = posts[2 * index + 1];
                        final right = 2 * index + 2 < posts.length
                            ? posts[2 * index + 2]
                            : null;
                        return NewsColumn(
                          twoColumns: true,
                          child: Padding(
                            padding: inset(bottom: KiroTokens.gutterMd),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: card(left)),
                                  const SizedBox(width: KiroTokens.gutterMd),
                                  // An odd one out keeps its half.
                                  Expanded(
                                    child: right == null
                                        ? const SizedBox.shrink()
                                        : card(right),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  : SliverChildBuilderDelegate(
                      childCount: rows,
                      (context, index) => NewsColumn(
                        child: Padding(
                          padding: inset(bottom: KiroTokens.gutterMd),
                          child: card(posts[index + 1]),
                        ),
                      ),
                    ),
            ),
            // Its own Obx: a page being asked for changes the footer and
            // nothing else. Read by the page, the two flags built every
            // story on screen again as each request went out.
            SliverToBoxAdapter(
              child: Obx(() => PagedFooter(
                    loading: feed.loadingMore.value,
                    error: feed.moreError.value,
                    onRetry: feed.retryMore,
                  )),
            ),
            SliverToBoxAdapter(
              child: Builder(
                builder: (context) => SizedBox(
                  key: const ValueKey('news-bottom-spacer'),
                  height: embedded ? bottomNavClearance(context) + 16 : 16,
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// What a list of rows has under the top of its viewport.
class _Place {
  /// Child [index], with the top of the viewport [part] of the way down it
  /// (0 at its top edge, 1 at its bottom edge).
  const _Place.child(int this.index, this.part);

  /// What comes before the rows (the lead story): they have not reached the
  /// top yet.
  const _Place.before()
      : index = null,
        part = 0;

  final int? index;
  final double part;
}

/// The rows of the News list: a [SliverList] that can be told which of its
/// children belongs under the top of the viewport.
///
/// It is told when its children are about to change shape under a scroll
/// position that stays ([_RenderNewsRows.keep]). Its next layout then asks
/// the viewport for the scroll offset that puts that child back (a sliver's
/// `scrollOffsetCorrection`, which is what a list uses when its own offsets
/// turn out wrong). That happens inside the frame's one layout: nothing is
/// drawn at the old offset, and no scroll is reported to the page, so
/// nothing asks for more stories or stops a drag.
class _NewsRows extends SliverList {
  const _NewsRows({super.key, required super.delegate});

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderNewsRows(childManager: context as SliverMultiBoxAdaptorElement);
}

class _RenderNewsRows extends RenderSliverList {
  _RenderNewsRows({required super.childManager});

  /// The most corrections one [keep] may ask for. Two do it when the child
  /// is near (one to move, none on the look after it); a child far from the
  /// old offset takes one or two more, each from a better guess. The
  /// viewport gives up on a frame after ten layouts for each of its slivers.
  static const _maxCorrections = 6;

  /// Closer than this (in logical pixels) is there.
  static const _near = 0.01;

  _Place? _keep;
  int _corrections = 0;

  /// What is under the top of the viewport, as last laid out. Null before
  /// the first layout.
  _Place? get place {
    final viewport = parent;
    if (geometry == null || viewport is! RenderViewportBase) return null;
    final scrolled = viewport.offset.pixels - constraints.precedingScrollExtent;
    final last = lastChild;
    if (scrolled <= 0 || last == null) return const _Place.before();
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final top = childScrollOffset(child);
      if (top == null || !child.hasSize) continue;
      final height = paintExtentOf(child);
      if (top + height > scrolled) {
        return _Place.child(
          indexOf(child),
          height > 0 ? ((scrolled - top) / height).clamp(0.0, 1.0) : 0,
        );
      }
    }
    // Scrolled past the last row, to the footer: the end of that row.
    return _Place.child(indexOf(last), 1);
  }

  /// Has the next layout put [place] under the top of the viewport.
  void keep(_Place place) {
    _keep = place;
    _corrections = 0;
    markNeedsLayout();
  }

  /// Drops a [keep] that no layout has used.
  void forget() => _keep = null;

  @override
  void performLayout() {
    super.performLayout();
    final keep = _keep;
    // A correction of the list's own goes first: it is laid out again.
    if (keep == null || geometry!.scrollOffsetCorrection != null) return;
    final by = _corrections < _maxCorrections ? _correctionFor(keep) : null;
    if (by == null) {
      _keep = null;
      return;
    }
    _corrections++;
    // The viewport moves its offset by this much and lays its slivers out
    // again, this one included, which then looks once more.
    geometry = SliverGeometry(scrollOffsetCorrection: by);
  }

  /// How far the viewport's offset is from showing [keep], or null when it
  /// shows it (or nothing can be done).
  double? _correctionFor(_Place keep) {
    final viewport = parent;
    final first = firstChild;
    final last = lastChild;
    if (viewport is! RenderViewportBase || first == null || last == null) {
      return null;
    }
    final before = constraints.precedingScrollExtent;
    final pixels = viewport.offset.pixels;
    final index = keep.index;
    double want;
    if (index == null) {
      // The lead story was showing. It still is, unless it is now shorter
      // than the offset: then it is just off the top, with the first rows
      // under it as they were.
      if (pixels <= before) return null;
      want = before;
    } else {
      final firstIndex = indexOf(first);
      final lastIndex = indexOf(last);
      final start = childScrollOffset(first)!;
      final end = childScrollOffset(last)! + paintExtentOf(last);
      double at;
      if (index < firstIndex || index > lastIndex) {
        // Too far from the offset to have been laid out. Go about where it
        // will be, by the height of the rows that are: the layout on the
        // way there measures the ones between, and the next look is exact.
        final each = (end - start) / (lastIndex - firstIndex + 1);
        at = index < firstIndex
            ? start - (firstIndex - index - keep.part) * each
            : end + (index - lastIndex - 1 + keep.part) * each;
      } else {
        var child = first;
        while (indexOf(child) != index) {
          child = childAfter(child)!;
        }
        at = childScrollOffset(child)! + keep.part * paintExtentOf(child);
      }
      want = before + math.max(0.0, at);
      // Not past the end of the rows: a tall window near the end of the
      // list shows that end, with no gap under it to spring back from.
      if (lastIndex == childManager.childCount - 1) {
        want = math.min(
          want,
          math.max(0.0, before + end - constraints.viewportMainAxisExtent),
        );
      }
    }
    final by = want - pixels;
    return by.abs() < _near ? null : by;
  }
}
