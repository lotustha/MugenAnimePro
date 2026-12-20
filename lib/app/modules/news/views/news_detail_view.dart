import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/content/article_parser.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_detail_controller.dart';
import 'package:suraj_anime/app/modules/news/news_motion.dart';
import 'package:suraj_anime/app/modules/news/views/article_body.dart';
import 'package:suraj_anime/app/modules/news/views/article_motion.dart';
import 'package:suraj_anime/app/modules/news/views/news_cards.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/empty_state.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/page_app_bar.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// One news article.
///
/// Opened from the list it has the list's item, so the headline, the picture
/// and the summary are up at once and the body follows. Opened from a link
/// (a `/news/<slug>` inside another article, an in-app message) it has only
/// a slug: a skeleton of the page until the post is in, never a blank page.
///
/// The page owns its controller, as a widget's State owns a
/// `PagedController`: it starts it in `initState` and deletes it in
/// `dispose`. The controller is not in Get, so two articles on the stack
/// each have their own.
///
/// How it moves (all of it off when the system has animations off):
///
/// - the picture of the card that was tapped flies into the header's (a
///   page opened with no card has nothing to fly: its picture fades in);
/// - the headline, the meta line, the summary and the first blocks rise in,
///   once, when the page first has a post to show;
/// - a body on its way is a shimmering skeleton, which the body, or the
///   message of a load that failed, cross-fades over;
/// - scrolling folds the picture away slower than the text and dims it,
///   fills the reading line under the bar, and puts the headline in the bar
///   once it has scrolled under it.
///
/// What follows the scroll listens to a notifier of its own: the page is
/// never built again by a scroll, and the body never painted again by one.
class NewsDetailView extends StatefulWidget {
  const NewsDetailView({super.key, this.controller});

  /// For tests. By default the page makes its own from the route's
  /// arguments.
  final NewsDetailController? controller;

  @override
  State<NewsDetailView> createState() => _NewsDetailViewState();
}

/// What is under the header.
enum _Tail { loading, body, message }

class _NewsDetailViewState extends State<NewsDetailView>
    with TickerProviderStateMixin {
  late final NewsDetailController c =
      widget.controller ?? NewsDetailController();

  /// The opening: played once, when the page first has a post.
  late final ArticleEntrance _entrance;

  /// 0 to 1 as what is under the header (the skeleton, the body, a message)
  /// comes in. At 1 whenever nothing is changing.
  late final AnimationController _reveal;

  /// 1 to 0 over the same time: the skeleton the body is replacing.
  late final Animation<double> _leaving;

  /// Lets go of a pull at the top of the page.
  late final AnimationController _release;
  double _pullFrom = 0;

  // What the scroll moves. Each has its own listeners: the picture, the
  // bar's title, the reading line.
  /// How far the page is scrolled, no further than [_headRange]: the picture
  /// is gone by then, and nothing else reads it, so nothing is told.
  final _scrolled = ValueNotifier<double>(0);

  /// At least the picture's height: 16:9 of the window's width.
  double _headRange = 0;

  /// How far the top of the page is pulled past its end.
  final _pull = ValueNotifier<double>(0);
  late final Listenable _pictureMotion = Listenable.merge([_scrolled, _pull]);
  final _progress = ValueNotifier<double?>(null);
  final _headlineInBar = ValueNotifier<bool>(false);

  /// Whether the picture is where a flight back to the list can start.
  final _heroLive = ValueNotifier<bool>(true);

  /// Whether the skeleton is still fading out over what replaced it.
  final _ghost = ValueNotifier<bool>(false);

  final _headlineKey = GlobalKey();

  /// Where the headline ends, down the page. Null until measured.
  double? _headlineEnd;
  double? _measuredExtent;

  final _subscriptions = <StreamSubscription<Object?>>[];
  _Tail _tail = _Tail.loading;

  /// Whether the last build was of the article (there was a post), not of
  /// the page-wide skeleton or message.
  bool _pageBuilt = false;
  bool _still = false;

  /// The tag the picture flies under: the list's, for a page opened with
  /// the list's item, which is a page opened from a card. Kept for the
  /// page's life.
  ///
  /// Null for a page opened by a slug alone (a link in another article, an
  /// in-app message): no card was tapped, so there is nothing to fly from
  /// or back to. With the list's tag such a page would still be paired, on
  /// Back, with the card of the same post in a News tab that is built but
  /// not showing, and its picture would fly across another tab to it.
  Object? _heroTag;

  /// The summary that stood under the headline while the body was on its
  /// way, when there was one: it leaves with the skeleton.
  String? _standIn;

  /// Where the page was when the reading line last moved.
  double _progressAt = 0;

  /// The decode bound of the row's thumbnail this page was opened from.
  int? _thumbHeight;

  @override
  void initState() {
    super.initState();
    _entrance = ArticleEntrance(vsync: this);
    _reveal =
        AnimationController(vsync: this, duration: kArticleCrossFade, value: 1)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) _ghost.value = false;
          });
    _leaving = ReverseAnimation(_reveal);
    _release = AnimationController(vsync: this, duration: kArticleCrossFade)
      ..addListener(() => _pull.value = _pullFrom *
          (1 - Curves.easeOutCubic.transform(_release.value)));
    // Before the load starts: what the controller has now is the list's
    // item, or nothing.
    final seed = c.post.value;
    if (seed != null) _heroTag = newsHeroTag(seed);
    c.onStart();
    final arguments = Get.arguments;
    if (arguments is Map && arguments['slug'] == c.slug) {
      final thumb = arguments['thumbHeight'];
      if (thumb is int && thumb > 0) _thumbHeight = thumb;
    }
    _tail = _tailNow();
    _subscriptions
      ..add(c.post.listen(_onPost))
      ..add(c.article.listen((_) => _onTail()))
      ..add(c.error.listen((_) => _onTail()));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _headRange = MediaQuery.sizeOf(context).width * 9 / 16;
    if (_still) {
      // Whatever was moving is where it was going.
      if (_entrance.played) _entrance.controller.value = 1;
      _reveal.value = 1;
      _release.stop();
      _scrolled.value = 0;
      _pull.value = 0;
    }
    if (c.post.value != null) _entrance.play(still: _still);
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _entrance.dispose();
    _reveal.dispose();
    _release.dispose();
    _scrolled.dispose();
    _pull.dispose();
    _progress.dispose();
    _headlineInBar.dispose();
    _heroLive.dispose();
    _ghost.dispose();
    c.onDelete();
    super.dispose();
  }

  /// The first post the page has: the opening plays, once. A page opened
  /// from the list has it from the start ([didChangeDependencies]).
  void _onPost(Post? post) {
    if (post != null && mounted) _entrance.play(still: _still);
  }

  _Tail _tailNow() => c.article.value != null
      ? _Tail.body
      : c.error.value != null
          ? _Tail.message
          : _Tail.loading;

  /// What is under the header has changed: the new comes in over
  /// [kArticleCrossFade], and a skeleton it replaces goes out over the same.
  /// Nothing else starts this: not a rebuild, not a scroll.
  void _onTail() {
    if (!mounted) return;
    final next = _tailNow();
    if (next == _tail) return;
    final was = _tail;
    _tail = next;
    // With no article on screen yet, the whole page is fading in instead.
    if (!_pageBuilt || _still) {
      _ghost.value = false;
      _reveal.value = 1;
      return;
    }
    _ghost.value = was == _Tail.loading;
    _reveal.forward(from: 0);
  }

  // ---------------------------------------------------------------- scroll

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final metrics = notification.metrics;
    if (!_still) {
      if (notification is OverscrollNotification) {
        // A page that stops at its top (Android): the drag past it.
        if (notification.overscroll < 0 && notification.dragDetails != null) {
          _release.stop();
          _pull.value =
              math.min(kArticlePullMax, _pull.value - notification.overscroll);
        }
      } else if (metrics.pixels < 0) {
        // A page that follows the finger past its top (iOS).
        _release.stop();
        _pull.value = math.min(kArticlePullMax, -metrics.pixels);
      } else if (_pull.value > 0 &&
          !_release.isAnimating &&
          (notification is ScrollEndNotification ||
              notification is ScrollUpdateNotification)) {
        _pullFrom = _pull.value;
        _release.forward(from: 0);
      }
    }
    _follow(metrics);
    return false;
  }

  /// The page's extent changed: the body came in, a picture was laid out,
  /// the window turned. Sent after the frame, so the headline can be found.
  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    if (_headlineEnd == null || _measuredExtent != metrics.maxScrollExtent) {
      _measuredExtent = metrics.maxScrollExtent;
      _measureHeadline();
    }
    _follow(metrics);
    return false;
  }

  void _measureHeadline() {
    final box = _headlineKey.currentContext?.findRenderObject();
    _headlineEnd = null;
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    _headlineEnd = viewport.getOffsetToReveal(box, 0).offset + box.size.height;
  }

  /// Hands the scroll position to what follows it. Never from inside a
  /// build or a layout: a listener would be marked for building in one.
  void _follow(ScrollMetrics metrics) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _apply(metrics);
      });
    } else {
      _apply(metrics);
    }
  }

  void _apply(ScrollMetrics metrics) {
    final offset = metrics.pixels;
    if (!_still) {
      _scrolled.value = offset.clamp(0.0, _headRange);
    }
    _heroLive.value = offset < kArticleHeroReturnLimit;
    _headlineInBar.value = articleTitleIsHeadline(offset, _headlineEnd);
    // No line under a skeleton or a message: there is nothing to read yet.
    final whole = c.article.value == null
        ? null
        : articleProgress(
            offset: offset,
            maxExtent: metrics.maxScrollExtent,
            viewport: metrics.viewportDimension,
          );
    final shown = _progress.value;
    // The extent is the lazy list's guess, and changes as blocks are laid
    // out: once the line is up it is carried along, not worked out afresh.
    _progress.value = whole == null || shown == null
        ? whole
        : articleProgressFollow(
            shown: shown,
            from: _progressAt,
            to: offset,
            maxExtent: metrics.maxScrollExtent,
          );
    _progressAt = offset;
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: PageAppBar(
        title: 'News',
        // The section's name, then the headline once it is under the bar.
        titleWidget: Obx(() => _BarTitle(
              headline: c.post.value?.title,
              showHeadline: _headlineInBar,
              still: still,
            )),
        actions: [
          // Off while there is nothing to share: still loading with no
          // item from the list, or failed with none.
          Obx(() {
            final ready = c.post.value != null;
            return PressScale(
              enabled: ready,
              child: IconButton(
                tooltip: 'Share',
                icon: const Icon(Icons.share_rounded),
                onPressed: ready ? c.share : null,
              ),
            );
          }),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Obx(() => _content(still)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ReadingProgressLine(progress: _progress),
          ),
        ],
      ),
    );
  }

  /// The page-wide skeleton, a page-wide message, or the article; one fades
  /// into the next.
  Widget _content(bool still) {
    final post = c.post.value;
    final article = c.article.value;
    final error = c.error.value;
    final retryToken = c.loads.value;
    _pageBuilt = post != null;
    final Widget child;
    if (post != null) {
      child = KeyedSubtree(
        key: const ValueKey('article'),
        child: _article(post, article, error, retryToken, still),
      );
    } else if (error != null) {
      child = CustomScrollView(
        key: ValueKey(error),
        slivers: [
          SliverFillRemaining(hasScrollBody: false, child: _message(error)),
        ],
      );
    } else {
      // Neither a post nor an error is a load that is out (the controller
      // clears the error when it asks again): the skeleton, never a blank.
      // A scroll view only so a short window clips what it cannot fit; it
      // never moves.
      child = SingleChildScrollView(
        key: const ValueKey('article-loading'),
        physics: const NeverScrollableScrollPhysics(),
        child: NewsColumn(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                pageGutter(context), 8, pageGutter(context), 0),
            child: const ArticleSkeleton(header: true),
          ),
        ),
      );
    }
    return AnimatedSwitcher(
      duration: still ? Duration.zero : kArticleCrossFade,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeOut,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, if (current != null) current],
      ),
      child: child,
    );
  }

  Widget _article(Post post, Article? article, NewsDetailError? error,
      Object? retryToken, bool still) {
    final gutter = pageGutter(context);
    final source = article?.sourceUrl;
    final summary = post.summary.trim();
    // Until the body is in, the summary stands for it. After that it stays
    // only where the body does not open with it (the lede exists only in the
    // summary), so the story does not start mid-thought.
    final showSummary = summary.isNotEmpty &&
        (article == null || articleNeedsStandfirst(summary, article));
    if (article == null) _standIn = showSummary ? summary : null;
    // The summary the body has just taken the place of.
    final replaced = article != null && !showSummary ? _standIn : null;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: NewsColumn(
                child: _header(post, article, showSummary ? summary : null,
                    retryToken, still),
              ),
            ),
            // What the body (or a message) is taking over from, for as long
            // as the cross-fade: it takes no room, and is drawn from the
            // header's end, where it stood, over the first of what replaced
            // it. A sliver of its own, so it fades whatever part of the
            // page is on screen.
            ValueListenableBuilder<bool>(
              valueListenable: _ghost,
              builder: (context, leaving, _) => !leaving
                  ? const SliverToBoxAdapter()
                  : SliverOverlay(
                      key: const ValueKey('article-skeleton-leaving'),
                      child: NewsColumn(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: gutter),
                          // Not read out: what replaced it is.
                          child: ExcludeSemantics(
                            child: FadeTransition(
                              opacity: _leaving,
                              child: _Leaving(
                                summary: replaced,
                                rise: _entrance.piece(ArticleEntrance.summary),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            if (article != null)
              SliverFadeTransition(
                opacity: _reveal,
                sliver: ArticleBody(
                  article: article,
                  onLink: c.openLink,
                  retryToken: retryToken,
                  entranceOf: _entrance.block,
                ),
              )
            else if (error != null)
              SliverToBoxAdapter(
                child: NewsColumn(
                  child:
                      FadeTransition(opacity: _reveal, child: _message(error)),
                ),
              )
            else
              // The body is on its way under what the list handed over.
              SliverToBoxAdapter(
                child: NewsColumn(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: FadeTransition(
                      opacity: _reveal,
                      child: const ArticleSkeleton(),
                    ),
                  ),
                ),
              ),
            if (source != null)
              SliverToBoxAdapter(
                child: NewsColumn(
                  child: FadeTransition(
                    opacity: _reveal,
                    child: _Source(
                      host: article?.sourceHost,
                      onOpen: c.openSource,
                    ),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: _BottomSpace()),
          ],
        ),
      ),
    );
  }

  /// The picture (when the post has one), the whole headline, its age and
  /// source, and [summary] while it is still needed (null once it is not).
  Widget _header(Post post, Article? article, String? summary,
      Object? retryToken, bool still) {
    final gutter = pageGutter(context);
    final age = post.ageLabel;
    final host = article?.sourceHost;
    return Container(
      // The full column: with no picture a short headline would otherwise be
      // centred in a tablet's column.
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.imageUrl.isNotEmpty) ...[
            _HeaderPicture(
              url: post.imageUrl,
              tag: _heroTag,
              thumbHeight: _thumbHeight,
              retryToken: retryToken,
              motion: _pictureMotion,
              scrolled: _scrolled,
              pull: _pull,
              heroLive: _heroLive,
              still: still,
            ),
            const SizedBox(height: 12),
          ],
          // The headline is the content: it wraps in full, never cut.
          KeyedSubtree(
            key: _headlineKey,
            child: Rise(
              animation: _entrance.piece(ArticleEntrance.headline),
              child: Text(post.title, style: kPageTitleStyle),
            ),
          ),
          if (age != null || host != null) ...[
            const SizedBox(height: 8),
            Rise(
              animation: _entrance.piece(ArticleEntrance.meta),
              child: MetaLine([age, host], maxLines: 2),
            ),
          ],
          const SizedBox(height: 16),
          if (summary != null) ...[
            Rise(
              animation: _entrance.piece(ArticleEntrance.summary),
              child: _Summary(summary),
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _message(NewsDetailError error) {
    switch (error) {
      case NewsDetailError.offline:
        return EmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Couldn’t load this article',
          body: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: c.load,
        );
      case NewsDetailError.gone:
        return EmptyState(
          icon: Icons.article_outlined,
          title: 'This article is gone',
          body: 'It may have been removed. There is more in News.',
          actionLabel: 'Go back',
          onAction: () => Get.back<void>(),
        );
    }
  }
}

/// The list's summary, under the headline.
class _Summary extends StatelessWidget {
  const _Summary(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: kBodyStyle.copyWith(color: AppColors.textMuted));
}

/// What stood under the header while the body was on its way, as it goes:
/// the skeleton (still now, no shimmer), under the [summary] the body has
/// taken the place of when it has. The header ends where that summary
/// began, so drawn from the header's end both are exactly where they were,
/// and neither moves as it fades.
class _Leaving extends StatelessWidget {
  const _Leaving({required this.summary, required this.rise});

  final String? summary;

  /// The summary's piece of the opening: one that was still rising goes on
  /// from where it was.
  final Animation<double> rise;

  @override
  Widget build(BuildContext context) {
    final summary = this.summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (summary != null) ...[
          Rise(animation: rise, child: _Summary(summary)),
          const SizedBox(height: 16),
        ],
        const ArticleSkeleton(still: true),
      ],
    );
  }
}

/// The bar's title: the section's name, cross-faded to the article's
/// headline (one line) while [showHeadline]. Only this is built again when
/// the scroll crosses the headline.
class _BarTitle extends StatelessWidget {
  const _BarTitle({
    required this.headline,
    required this.showHeadline,
    required this.still,
  });

  /// Null while the page has no post.
  final String? headline;
  final ValueListenable<bool> showHeadline;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final headline = this.headline?.trim() ?? '';
    return ValueListenableBuilder<bool>(
      valueListenable: showHeadline,
      builder: (context, scrolledPast, _) {
        final asHeadline = scrolledPast && headline.isNotEmpty;
        return AnimatedSwitcher(
          duration: still ? Duration.zero : kArticleCrossFade,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeOut,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previous, if (current != null) current],
          ),
          child: Text(
            asHeadline ? headline : 'News',
            key: ValueKey<bool>(asHeadline),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // The bar's own style for the section; a size down for a
            // headline, which is long.
            style: asHeadline
                ? kSectionTitleStyle
                : kPageTitleStyle.copyWith(color: AppColors.text),
          ),
        );
      },
    );
  }
}

/// The article's picture: 16:9 at radius 12, under the tag it shares with
/// the list's card when the page was opened from one.
///
/// As the page scrolls it stays behind (its top moves slower than the text,
/// its bottom edge with it, so it folds away) and dims; a pull at the top
/// of the page stretches it a little. All of that is a transform, a clip
/// and a tint driven by [motion]: nothing is laid out, and the picture
/// itself is not built again.
class _HeaderPicture extends StatelessWidget {
  const _HeaderPicture({
    required this.url,
    required this.tag,
    required this.thumbHeight,
    required this.retryToken,
    required this.motion,
    required this.scrolled,
    required this.pull,
    required this.heroLive,
    required this.still,
  });

  final String url;

  /// Null for a page that was not opened from a card: its picture does not
  /// fly, it fades in.
  final Object? tag;

  /// The bound the list's row decoded this picture at, when the page was
  /// opened from one: that decode is in memory, and is drawn under the full
  /// one until it is ready, so the picture that flew in is not replaced by
  /// an empty box.
  final int? thumbHeight;

  /// Passed to the picture: it changes with each load of the post, so a
  /// picture that failed is asked for again by the page's `Retry`.
  final Object? retryToken;

  final Listenable motion;
  final ValueListenable<double> scrolled;
  final ValueListenable<double> pull;
  final ValueListenable<bool> heroLive;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final thumbHeight = this.thumbHeight;
    final tag = this.tag;
    return LayoutBuilder(builder: (context, constraints) {
      final height = constraints.maxWidth * 9 / 16;
      final cacheWidth =
          context.cacheWidthFor(constraints.maxWidth).clamp(300, 1080).toInt();
      // The list's featured card asks for the same picture at the same
      // bound, so it is usually decoded already. Opened with no card (a
      // link), it fades in.
      ContentImage full(Color background) => ContentImage(
            url: url,
            cache: ContentCache.news,
            cacheWidth: cacheWidth,
            background: background,
            retryToken: retryToken,
            fadeDuration: still ? Duration.zero : kArticlePictureFade,
          );
      final Widget picture = thumbHeight == null
          ? full(AppColors.surface)
          : Stack(
              fit: StackFit.expand,
              children: [
                ContentImage(
                  url: url,
                  cache: ContentCache.news,
                  cacheHeight: thumbHeight,
                  retryToken: retryToken,
                ),
                full(Colors.transparent),
              ],
            );
      // In flight there is the card's picture under it, not the empty box.
      final flight = thumbHeight == null ? full(Colors.transparent) : null;
      final Widget hero = tag == null
          ? picture
          : ValueListenableBuilder<bool>(
              valueListenable: heroLive,
              child: picture,
              builder: (context, live, child) => NewsPictureHero(
                tag: tag,
                radius: kArticlePictureRadius,
                enabled: live,
                flight: flight,
                child: child!,
              ),
            );
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: still
            ? ClipRRect(borderRadius: kArticlePictureRadius, child: hero)
            : RepaintBoundary(
                child: AnimatedBuilder(
                  animation: motion,
                  child: hero,
                  builder: (context, child) {
                    final lag = articleParallax(scrolled.value, height);
                    return Transform.translate(
                      offset: Offset(0, lag),
                      child: Transform.scale(
                        scale: articleStretch(pull.value),
                        alignment: Alignment.bottomCenter,
                        child: ClipRRect(
                          borderRadius: kArticlePictureRadius,
                          clipper: _FoldClipper(kArticlePictureRadius, lag),
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(
                                  alpha: articleDim(scrolled.value, height)),
                            ),
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      );
    });
  }
}

/// The picture's clip while it lags [fold] behind the page: its own rounded
/// box, less what the page has already scrolled past at its bottom edge.
class _FoldClipper extends CustomClipper<RRect> {
  const _FoldClipper(this.radius, this.fold);

  final BorderRadius radius;
  final double fold;

  @override
  RRect getClip(Size size) => radius.toRRect(Rect.fromLTRB(
      0, 0, size.width, math.max(0.0, size.height - fold)));

  @override
  bool shouldReclip(_FoldClipper old) =>
      old.fold != fold || old.radius != radius;
}

/// Where the story came from: the way to the whole of it, and its host.
class _Source extends StatelessWidget {
  const _Source({required this.host, required this.onOpen});

  final String? host;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    final host = this.host;
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PressScale(
            child: SecondaryButton(
              icon: Icons.open_in_new_rounded,
              label: 'Read the full story',
              onPressed: onOpen,
            ),
          ),
          if (host != null) ...[
            const SizedBox(height: 8),
            Text('Source: $host', style: kCaptionStyle),
          ],
        ],
      ),
    );
  }
}

/// The end of the page: 24, and the system's bottom inset.
class _BottomSpace extends StatelessWidget {
  const _BottomSpace();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('article-bottom-spacer'),
      height: 24 + MediaQuery.paddingOf(context).bottom,
    );
  }
}
