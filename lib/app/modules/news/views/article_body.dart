import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/content/article_parser.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/modules/news/views/article_motion.dart';
import 'package:suraj_anime/app/modules/news/views/news_cards.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// A news article's body, drawn from the parser's blocks with the app's own
/// widgets. A sliver: it goes straight into the page's `CustomScrollView`
/// and builds only the blocks near the screen.
///
/// Only a span that carries an `href` can be tapped, and the parser gives
/// one only to a link the app will open. [onLink] gets that `href`.
class ArticleBody extends StatefulWidget {
  const ArticleBody({
    super.key,
    required this.article,
    required this.onLink,
    this.retryToken,
    this.entranceOf,
  });

  final Article article;
  final void Function(String href) onLink;

  /// Passed to the body's pictures: change it to load a failed one again.
  final Object? retryToken;

  /// The opening animation of block `index`, or null for a block that has
  /// none. The page gives the first few a slice of its entrance, so they
  /// rise in after the headline; with none given every block is simply
  /// there.
  final Animation<double>? Function(int index)? entranceOf;

  @override
  State<ArticleBody> createState() => _ArticleBodyState();
}

class _ArticleBodyState extends State<ArticleBody> {
  // One recognizer per link, keyed by (block, span), made when its block is
  // first built. A TextSpan does not own its recognizer: this State does,
  // and disposes them with itself or with the article they belong to.
  final Map<(int, int), TapGestureRecognizer> _taps = {};

  @override
  void didUpdateWidget(ArticleBody old) {
    super.didUpdateWidget(old);
    if (!identical(old.article, widget.article)) _disposeTaps();
  }

  @override
  void dispose() {
    _disposeTaps();
    super.dispose();
  }

  void _disposeTaps() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    _taps.clear();
  }

  TapGestureRecognizer _tapFor(int block, int span, String href) {
    final tap = _taps[(block, span)] ??= TapGestureRecognizer();
    // Read at tap time, so a new onLink is used without a new recognizer.
    tap.onTap = () => widget.onLink(href);
    return tap;
  }

  @override
  Widget build(BuildContext context) {
    final blocks = widget.article.blocks;
    return SliverList.builder(
      itemCount: blocks.length,
      itemBuilder: (context, index) {
        final entrance = widget.entranceOf?.call(index);
        final block = _block(context, index);
        return NewsColumn(
          // The full column, so a short block starts at the gutter instead
          // of being centred in a tablet's column.
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pageGutter(context)),
              child: entrance == null
                  ? block
                  : Rise(animation: entrance, child: block),
            ),
          ),
        );
      },
    );
  }

  Widget _block(BuildContext context, int index) {
    final blocks = widget.article.blocks;
    final block = blocks[index];
    switch (block.type) {
      case ArticleBlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _text(index, block, kArticleBodyStyle),
        );
      case ArticleBlockType.heading:
        final major = block.level <= 2;
        return Padding(
          padding: EdgeInsets.only(top: major ? 12 : 4, bottom: 8),
          child: _text(
              index, block, major ? kHeadlineStyle : kSectionTitleStyle),
        );
      case ArticleBlockType.bullet:
      case ArticleBlockType.numbered:
        final next = index + 1 < blocks.length ? blocks[index + 1].type : null;
        final listGoesOn = next == ArticleBlockType.bullet ||
            next == ArticleBlockType.numbered;
        final markStyle = kArticleBodyStyle.copyWith(color: AppColors.textMuted);
        final Widget mark = block.type == ArticleBlockType.bullet
            ? SizedBox(width: 20, child: Text('•', style: markStyle))
            // At least as wide as a bullet's mark, wider for "10.".
            : ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 20),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text('${block.level}.',
                      softWrap: false, style: markStyle),
                ),
              );
        return Padding(
          padding: EdgeInsets.only(bottom: listGoesOn ? 8 : 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // A later block of an item keeps the mark's room, so it lines
              // up under the item's text whatever the number's width, but
              // the mark is not drawn or read out a second time.
              Visibility(
                visible: !block.continued,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: mark,
              ),
              Expanded(child: _text(index, block, kArticleBodyStyle)),
            ],
          ),
        );
      case ArticleBlockType.quote:
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: AppColors.border, width: 3),
              ),
            ),
            child: Padding(
              // The bar is painted inside the box: 3 for it, then 12.
              padding: const EdgeInsets.only(left: 15),
              child: _text(
                index,
                block,
                kArticleBodyStyle.copyWith(
                    fontStyle: FontStyle.italic, color: AppColors.textMuted),
              ),
            ),
          ),
        );
      case ArticleBlockType.image:
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: LayoutBuilder(
            builder: (context, constraints) => AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                // It fades in once decoded, instead of popping in.
                child: ContentImage(
                  url: block.src ?? '',
                  cache: ContentCache.news,
                  cacheWidth: context
                      .cacheWidthFor(constraints.maxWidth)
                      .clamp(300, 1080)
                      .toInt(),
                  retryToken: widget.retryToken,
                  fadeDuration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : kArticlePictureFade,
                ),
              ),
            ),
          ),
        );
      case ArticleBlockType.rule:
        return const Padding(
          padding: EdgeInsets.only(bottom: 16),
          child: Divider(height: 1, thickness: 1, color: AppColors.border),
        );
    }
  }

  /// The block's spans as one text in [base]. A link is the text colour with
  /// an underline, not a brand colour.
  Widget _text(int index, ArticleBlock block, TextStyle base) {
    return Text.rich(
      TextSpan(children: [
        for (var i = 0; i < block.spans.length; i++)
          _span(index, i, block.spans[i]),
      ]),
      style: base,
    );
  }

  TextSpan _span(int block, int index, ArticleSpan span) {
    final href = span.href;
    final linked = href != null;
    final styled = span.bold || span.italic || span.underline || linked;
    return TextSpan(
      text: span.text,
      style: !styled
          ? null
          : TextStyle(
              fontWeight: span.bold ? FontWeight.w700 : null,
              fontStyle: span.italic ? FontStyle.italic : null,
              decoration: span.underline || linked
                  ? TextDecoration.underline
                  : null,
              color: linked ? AppColors.text : null,
              decorationColor: linked ? AppColors.textMuted : null,
            ),
      recognizer: linked ? _tapFor(block, index, href) : null,
    );
  }
}
