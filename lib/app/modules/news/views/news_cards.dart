import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/news/news_format.dart';
import 'package:suraj_anime/app/modules/news/news_motion.dart';
import 'package:suraj_anime/app/modules/news/views/article_motion.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

// The pieces of the News list in the Kiro mock (docs/design/
// news-redesign.html): the lead story card, a row card, the loading
// skeleton, and the column that keeps them readable on a tablet.

/// The widest the news column gets; on a tablet it is centred.
const double kNewsColumnMaxWidth = 720;

/// From this width a tablet's News is two columns: the expanded size class,
/// applied to the pane.
const double kNewsTwoColumnMinWidth = 840;

/// A row's thumbnail: the mock's 80×80 (`w-20 h-20`).
const double kNewsThumb = 80;

/// The decode bound of a row's thumbnail at pixel ratio [dpr]. News pictures
/// are wide: bounded by the square's height, cover crops a sharp picture.
///
/// The article is told it too, so the picture that flies in from a row is
/// under its own until that one is decoded.
int newsThumbCacheHeight(double dpr) =>
    (kNewsThumb * dpr).round().clamp(80, 320);

/// Whether News is two columns in a pane [width] wide: the lead story with
/// its picture beside the text, and the rows two to a line under it.
///
/// Only on a tablet (a phone turned sideways is one column, as it was), and
/// only where the pane has the room. [width] is the width the page is given,
/// not the window's: beside the shell's side bar a wide window can leave a
/// pane in which two columns would each be narrower than a phone's.
bool newsTwoColumns(BuildContext c, double width) =>
    c.isTabletUi && width.isFinite && width >= kNewsTwoColumnMinWidth;

/// Centres [child] and caps it at [kNewsColumnMaxWidth] on a tablet layout;
/// on a phone it is [child].
///
/// It wraps each piece of the list rather than the scroll view, so the list
/// still spans the window and can be dragged from the margins.
class NewsColumn extends StatelessWidget {
  const NewsColumn({super.key, this.twoColumns = false, required this.child});

  /// True where News is two columns ([newsTwoColumns]): the cap is the
  /// width of two, so each column is still no wider than
  /// [kNewsColumnMaxWidth].
  final bool twoColumns;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.isTabletLayout) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              twoColumns ? 2 * kNewsColumnMaxWidth : kNewsColumnMaxWidth,
        ),
        child: child,
      ),
    );
  }
}

/// The card face every News card shares: `surface-container`, a hairline,
/// radius md, with the ink clipped to it.
class _CardFace extends StatelessWidget {
  const _CardFace({
    required this.onTap,
    required this.semanticLabel,
    required this.child,
  });

  final VoidCallback onTap;
  final String semanticLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: KiroTokens.surfaceContainer,
        shape: const RoundedRectangleBorder(
          borderRadius: KiroTokens.borderMd,
          side: BorderSide(color: KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: KiroTokens.onSurface.withValues(alpha: 0.08),
          highlightColor: KiroTokens.onSurface.withValues(alpha: 0.04),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// What a screen reader says for a card: badge, categories, headline, age.
String _spoken(Post post, {String? badge, String? age, String? category}) =>
    [
      if (badge != null) badge,
      if (category != null && category.isNotEmpty) category,
      post.title,
      if (age != null) age,
    ].join(', ');

/// The newest post: a 16:9 picture with a NEW badge (under a day old) and
/// its age on it, then the category line, the whole headline and two lines
/// of summary. All of it is one tap target.
class NewsHeroCard extends StatelessWidget {
  const NewsHeroCard({
    super.key,
    required this.post,
    required this.onTap,
    this.retryToken,
    this.sideBySide = false,
    this.now,
  });

  final Post post;
  final VoidCallback onTap;

  /// Passed to the picture: change it to load a failed one again.
  final Object? retryToken;

  /// True where News is two columns ([newsTwoColumns]): the text, then the
  /// picture beside it. Stretched across both columns, the picture alone would fill a
  /// tablet held sideways.
  final bool sideBySide;

  /// The clock the age and the badge are read against; the real one when
  /// null.
  final DateTime? now;

  /// The badge's word. "NEW", not "BREAKING": the API says when a post was
  /// made, not how urgent it is.
  static const badgeLabel = 'NEW';

  /// [picture] under the tag it shares with the article. The card's shape
  /// clips it: the top corners, or the right ones beside the text.
  Widget _flying(Widget picture) {
    if (post.imageUrl.isEmpty) return picture;
    const corner = Radius.circular(KiroTokens.radiusMd);
    return NewsPictureHero(
      tag: newsHeroTag(post),
      radius: sideBySide
          ? const BorderRadius.horizontal(right: corner)
          : const BorderRadius.vertical(top: corner),
      overlay: const _LeadGradient(),
      child: picture,
    );
  }

  @override
  Widget build(BuildContext context) {
    final clock = now ?? DateTime.now();
    final when = post.createdTime;
    final age = newsAgeLabel(when, clock);
    final fresh = newsIsFresh(when, clock);
    final category = newsCategoryLine(post);
    // The API's text as it came: a summary of spaces or line breaks is no
    // summary, and one that starts with a line break has no blank first line.
    final summary = post.summary.trim();

    final Widget picture = LayoutBuilder(
      builder: (context, constraints) => AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // With no picture this is the plain surface box. With one, it
            // flies into the article's header, the gradient fading off it.
            _flying(
              ContentImage(
                url: post.imageUrl,
                cache: ContentCache.news,
                background: KiroTokens.surfaceContainerHigh,
                cacheWidth: context
                    .cacheWidthFor(constraints.maxWidth)
                    .clamp(300, 1080)
                    .toInt(),
                retryToken: retryToken,
              ),
            ),
            const _LeadGradient(),
            if (fresh)
              const Positioned(
                key: ValueKey('news-badge'),
                top: KiroTokens.gutterSm,
                left: KiroTokens.gutterSm,
                child: _Badge(),
              ),
            if (age != null)
              Positioned(
                right: KiroTokens.gutterSm,
                bottom: KiroTokens.gutterSm,
                child: Text(
                  age,
                  maxLines: 1,
                  style: KiroText.labelSm.copyWith(
                    color: KiroTokens.onSurfaceVariant,
                    fontFeatures: KiroText.tabular,
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    final text = Padding(
      padding: const EdgeInsets.all(KiroTokens.gutterMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (category.isNotEmpty) ...[
            Text(
              category,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KiroText.labelSm.copyWith(color: KiroTokens.tertiary),
            ),
            const SizedBox(height: KiroTokens.gutterXs),
          ],
          // The headline is the content: no line limit, like the article.
          Text(post.title, style: KiroText.headlineMd),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: KiroTokens.gutterXs),
            Text(
              summary,
              // Beside the picture there is its height to fill.
              maxLines: sideBySide ? 4 : 2,
              overflow: TextOverflow.ellipsis,
              style: KiroText.bodySm
                  .copyWith(color: KiroTokens.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );

    return _CardFace(
      onTap: onTap,
      semanticLabel: _spoken(post,
          badge: fresh ? badgeLabel : null, age: age, category: category),
      child: sideBySide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: text),
                Expanded(child: picture),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [picture, text],
            ),
    );
  }
}

/// The gradient over the lead story's picture: `bg-gradient-to-t
/// from-surface-container-lowest via-surface-container-lowest/40
/// to-transparent`.
class _LeadGradient extends StatelessWidget {
  const _LeadGradient();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            KiroTokens.surfaceContainerLowest,
            Color(0x660A0E14),
            Color(0x000A0E14),
          ],
        ),
      ),
    );
  }
}

/// The lead story's `primary-container` badge, label-sm, radius 4.
class _Badge extends StatelessWidget {
  const _Badge();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: KiroTokens.primaryContainer,
        borderRadius: KiroTokens.borderXs,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterSm, vertical: 2),
        child: Text(
          NewsHeroCard.badgeLabel,
          maxLines: 1,
          style: KiroText.labelSm
              .copyWith(color: KiroTokens.onPrimaryContainer),
        ),
      ),
    );
  }
}

/// One post in the list, as the mock's compact card: an 80×80 thumbnail,
/// then its first category as a tag beside its age, and the headline in at
/// most two lines.
class NewsRow extends StatelessWidget {
  const NewsRow({
    super.key,
    required this.post,
    required this.onTap,
    this.retryToken,
    this.now,
  });

  final Post post;
  final VoidCallback onTap;

  /// Passed to the picture: change it to load a failed one again.
  final Object? retryToken;

  /// The clock the age is read against; the real one when null.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final age = newsAgeLabel(post.createdTime, now ?? DateTime.now());
    final category = post.categories.isEmpty ? null : post.categories.first;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return _CardFace(
      onTap: onTap,
      semanticLabel: _spoken(post, age: age, category: category),
      child: Padding(
        padding: const EdgeInsets.all(KiroTokens.gutterSm),
        child: Row(
          children: [
            SizedBox.square(
              dimension: kNewsThumb,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: KiroTokens.borderSm,
                  border: Border.all(color: KiroTokens.outlineVariant),
                ),
                child: ClipRRect(
                  borderRadius: KiroTokens.borderSm,
                  child: post.imageUrl.isEmpty
                      ? const ColoredBox(
                          color: KiroTokens.surfaceContainerHigh,
                          child: Center(
                            child: Icon(Icons.article_outlined,
                                size: 24, color: KiroTokens.outline),
                          ),
                        )
                      // It flies into the article's header from here.
                      : NewsPictureHero(
                          tag: newsHeroTag(post),
                          radius: KiroTokens.borderSm,
                          child: ContentImage(
                            url: post.imageUrl,
                            cache: ContentCache.news,
                            background: KiroTokens.surfaceContainerHigh,
                            cacheHeight: newsThumbCacheHeight(dpr),
                            retryToken: retryToken,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (category != null || age != null) ...[
                    Row(
                      children: [
                        if (category != null)
                          Flexible(
                            child: KiroTag(
                              label: category.toUpperCase(),
                              accent: newsTagIsAccent(category),
                              fill: KiroTokens.surfaceContainerHigh,
                              horizontal: 6,
                            ),
                          ),
                        if (category != null && age != null)
                          const SizedBox(width: KiroTokens.gutterXs),
                        if (age != null)
                          Text(
                            age,
                            maxLines: 1,
                            style: KiroText.labelSm.copyWith(
                              color: KiroTokens.onSurfaceVariant,
                              fontFeatures: KiroText.tabular,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: KiroTokens.gutterXs),
                  ],
                  Text(
                    post.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.titleMd,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The list's shape while the first load is out and nothing is cached: the
/// lead card, the section heading, and six row cards (two to a line where
/// the list will be two columns). Still (no shimmer) and not scrollable.
class NewsSkeleton extends StatelessWidget {
  const NewsSkeleton({super.key});

  static const _rows = 6;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      // The shape the list will have in the width the page is given.
      child: LayoutBuilder(builder: (context, box) {
        final gutter = pageGutter(context);
        final twoColumns = newsTwoColumns(context, box.maxWidth);
        const row = _SkeletonRow();
        // A scroll view only so a short window clips the rows it cannot fit
        // instead of overflowing; it never moves.
        return SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: NewsColumn(
            twoColumns: twoColumns,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  gutter, KiroTokens.gutterMd, gutter, KiroTokens.gutterMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SkeletonLead(sideBySide: twoColumns),
                  const SizedBox(height: kKiroSectionGap),
                  const SizedBox(
                    height: kKiroHeadingHeight,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: KiroTextSkeleton(
                          lineHeight: 22, widthFactor: 0.4),
                    ),
                  ),
                  const SizedBox(height: kKiroHeadingGap),
                  if (twoColumns)
                    for (var i = 0; i < _rows; i += 2) ...[
                      const Row(children: [
                        Expanded(child: row),
                        SizedBox(width: KiroTokens.gutterMd),
                        Expanded(child: row),
                      ]),
                      const SizedBox(height: KiroTokens.gutterMd),
                    ]
                  else
                    for (var i = 0; i < _rows; i++) ...[
                      row,
                      const SizedBox(height: KiroTokens.gutterMd),
                    ],
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// The lead card's skeleton: the card, its 16:9 picture, a category bar and
/// two headline bars.
class _SkeletonLead extends StatelessWidget {
  const _SkeletonLead({required this.sideBySide});
  final bool sideBySide;

  @override
  Widget build(BuildContext context) {
    const picture = AspectRatio(
      aspectRatio: 16 / 9,
      child: KiroSkeleton(radius: BorderRadius.zero, border: false),
    );
    const text = Padding(
      padding: EdgeInsets.all(KiroTokens.gutterMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KiroTextSkeleton(lineHeight: 14, widthFactor: 0.3),
          SizedBox(height: KiroTokens.gutterXs),
          KiroTextSkeleton(lineHeight: 24, widthFactor: 0.92),
          KiroTextSkeleton(lineHeight: 24, widthFactor: 0.6),
          SizedBox(height: KiroTokens.gutterXs),
          KiroTextSkeleton(lineHeight: 16, widthFactor: 0.8),
        ],
      ),
    );
    return DecoratedBox(
      key: const ValueKey('news-skeleton-lead'),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: KiroTokens.borderMd,
        child: sideBySide
            ? const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: text), Expanded(child: picture)],
              )
            : const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [picture, text],
              ),
      ),
    );
  }
}

/// A row card's skeleton: the 80×80 thumb, a tag bar and two title bars.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('news-skeleton-row'),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: const Padding(
        padding: EdgeInsets.all(KiroTokens.gutterSm),
        child: Row(
          children: [
            KiroSkeleton(
              width: kNewsThumb,
              height: kNewsThumb,
              border: false,
            ),
            SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KiroTextSkeleton(lineHeight: 18, widthFactor: 0.35),
                  SizedBox(height: KiroTokens.gutterXs),
                  KiroTextSkeleton(lineHeight: 20, widthFactor: 1),
                  KiroTextSkeleton(lineHeight: 20, widthFactor: 0.6),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
