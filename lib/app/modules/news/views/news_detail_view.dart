import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/content/article_parser.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_detail_controller.dart';
import 'package:suraj_anime/app/modules/news/views/article_body.dart';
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
/// a slug: a spinner until the post is in, never a blank page.
///
/// The page owns its controller, as a widget's State owns a
/// `PagedController`: it starts it in `initState` and deletes it in
/// `dispose`. The controller is not in Get, so two articles on the stack
/// each have their own.
class NewsDetailView extends StatefulWidget {
  const NewsDetailView({super.key, this.controller});

  /// For tests. By default the page makes its own from the route's
  /// arguments.
  final NewsDetailController? controller;

  @override
  State<NewsDetailView> createState() => _NewsDetailViewState();
}

class _NewsDetailViewState extends State<NewsDetailView> {
  late final NewsDetailController c =
      widget.controller ?? NewsDetailController();

  @override
  void initState() {
    super.initState();
    c.onStart();
  }

  @override
  void dispose() {
    c.onDelete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: PageAppBar(
        title: 'News',
        actions: [
          // Off while there is nothing to share: still loading with no
          // item from the list, or failed with none.
          Obx(() => IconButton(
                tooltip: 'Share',
                icon: const Icon(Icons.share_rounded),
                onPressed: c.post.value == null ? null : c.share,
              )),
        ],
      ),
      body: Obx(() {
        final post = c.post.value;
        final article = c.article.value;
        final error = c.error.value;
        final retryToken = c.loads.value;
        // Neither a post nor an error is a load that is out (the controller
        // clears the error when it asks again): the spinner, never a blank.
        if (post == null) {
          return CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: error == null ? const _Spinner() : _message(error),
              ),
            ],
          );
        }
        final source = article?.sourceUrl;
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: NewsColumn(
                child: _Header(
                    post: post, article: article, retryToken: retryToken),
              ),
            ),
            if (article != null)
              ArticleBody(
                  article: article, onLink: c.openLink, retryToken: retryToken)
            else if (error != null)
              SliverToBoxAdapter(child: NewsColumn(child: _message(error)))
            else
              // The body is on its way under what the list handed over.
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: _Spinner(),
                ),
              ),
            if (source != null)
              SliverToBoxAdapter(
                child: NewsColumn(
                  child: _Source(
                    host: article?.sourceHost,
                    onOpen: c.openSource,
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: _BottomSpace()),
          ],
        );
      }),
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

/// The picture (when the post has one), the whole headline, its age and
/// source, and the summary while it is still needed.
class _Header extends StatelessWidget {
  const _Header(
      {required this.post, required this.article, required this.retryToken});

  final Post post;

  /// Null until the body has loaded.
  final Article? article;

  /// Passed to the picture: it changes with each load of the post, so a
  /// picture that failed is asked for again by the page's `Retry`.
  final Object? retryToken;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    final age = post.ageLabel;
    final host = article?.sourceHost;
    final summary = post.summary.trim();
    final loaded = article;
    // Until the body is in, the summary stands for it. After that it stays
    // only where the body does not open with it (the lede exists only in the
    // summary), so the story does not start mid-thought.
    final showSummary = summary.isNotEmpty &&
        (loaded == null || articleNeedsStandfirst(summary, loaded));
    return Container(
      // The full column: with no picture a short headline would otherwise be
      // centred in a tablet's column.
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.imageUrl.isNotEmpty) ...[
            LayoutBuilder(
              builder: (context, constraints) => AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  // The list's featured card asks for the same picture at
                  // the same bound, so it is usually decoded already.
                  child: ContentImage(
                    url: post.imageUrl,
                    cache: ContentCache.news,
                    cacheWidth: context
                        .cacheWidthFor(constraints.maxWidth)
                        .clamp(300, 1080)
                        .toInt(),
                    retryToken: retryToken,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          // The headline is the content: it wraps in full, never cut.
          Text(post.title, style: kPageTitleStyle),
          if (age != null || host != null) ...[
            const SizedBox(height: 8),
            MetaLine([age, host], maxLines: 2),
          ],
          const SizedBox(height: 16),
          if (showSummary) ...[
            Text(summary, style: kBodyStyle.copyWith(color: AppColors.textMuted)),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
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
          SecondaryButton(
            icon: Icons.open_in_new_rounded,
            label: 'Read the full story',
            onPressed: onOpen,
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

/// The kit's small spinner, centred in what it is given.
class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
            strokeWidth: 2, color: AppColors.brand),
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
