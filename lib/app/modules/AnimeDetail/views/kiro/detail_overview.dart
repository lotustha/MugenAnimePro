import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_countdown_timer/flutter_countdown_timer.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/genera.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/relative_time.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/genre_list.dart';

/// A section title of the detail page (Space Grotesk at title-lg).
class KiroDetailHeading extends StatelessWidget {
  const KiroDetailHeading(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(title, style: KiroText.sectionTitle),
      );
}

/// A `surface-container` card with a hairline at radius 8 and 12 inside:
/// the rate card, the Details card, the episode rows and the review cards.
class KiroDetailCard extends StatelessWidget {
  const KiroDetailCard({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(KiroTokens.gutterMd),
        child: child,
      ),
    );
  }
}

/// Synopsis: the heading, then body-md clamped to four lines with More /
/// Less when it is longer (the page's expand and collapse, as before).
class KiroSynopsis extends StatefulWidget {
  const KiroSynopsis(this.text, {super.key});
  final String text;

  @override
  State<KiroSynopsis> createState() => _KiroSynopsisState();
}

class _KiroSynopsisState extends State<KiroSynopsis> {
  static const _maxLines = 4;
  static final _style =
      KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant);
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const KiroDetailHeading('Synopsis'),
          const SizedBox(height: KiroTokens.gutterSm),
          LayoutBuilder(builder: (context, c) {
            final painter = TextPainter(
              text: TextSpan(text: widget.text, style: _style),
              maxLines: _maxLines,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: c.maxWidth);
            final long = painter.didExceedMaxLines;
            painter.dispose();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.text,
                  style: _style,
                  maxLines: _expanded ? null : _maxLines,
                  overflow: _expanded ? null : TextOverflow.ellipsis,
                ),
                if (long)
                  Semantics(
                    button: true,
                    label: _expanded ? 'Show less' : 'Read more',
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _expanded = !_expanded),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(minHeight: 44, minWidth: 44),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          widthFactor: 1,
                          child: Text(
                            _expanded ? 'Less' : 'More',
                            style: KiroText.labelMd
                                .copyWith(color: KiroTokens.primary),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}

/// The synopsis while the details load: its heading and four lines.
class KiroSynopsisSkeleton extends StatelessWidget {
  const KiroSynopsisSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      key: ValueKey('detail-synopsis-skeleton'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KiroDetailHeading('Synopsis'),
        SizedBox(height: KiroTokens.gutterSm),
        KiroTextSkeleton(lineHeight: 20),
        KiroTextSkeleton(lineHeight: 20),
        KiroTextSkeleton(lineHeight: 20),
        KiroTextSkeleton(lineHeight: 20, widthFactor: 0.55),
      ],
    );
  }
}

/// Initials in a `secondary-container` circle, or the commenter's photo.
class KiroAvatar extends StatelessWidget {
  const KiroAvatar(
      {super.key, required this.name, this.photoUrl, this.size = 28});
  final String name;
  final String? photoUrl;
  final double size;

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final letters = words.take(2).map((w) => w.characters.first.toUpperCase());
    final s = letters.join();
    return s.isEmpty ? '?' : s;
  }

  @override
  Widget build(BuildContext context) {
    final url = photoUrl ?? '';
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          color: KiroTokens.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: url.startsWith('http')
            ? Image(
                image: ResizeImage.resizeIfNeeded(
                    (size * 3).round(), null, CachedNetworkImageProvider(url)),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _initials(),
              )
            : _initials(),
      ),
    );
  }

  Widget _initials() => Text(
        initialsOf(name),
        maxLines: 1,
        style:
            KiroText.labelSm.copyWith(color: KiroTokens.onSecondaryContainer),
      );
}

/// "Kalpana Singh · a day ago".
class KiroCommentByline extends StatelessWidget {
  const KiroCommentByline({super.key, required this.comment});
  final AnimeComment comment;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    final age = relativeTimeLabel(
        ageSeconds: c.ageSeconds, iso: c.createdAtIso, mysql: c.createdAt);
    return Row(
      children: [
        Flexible(
          child: Text(
            c.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KiroText.labelMd,
          ),
        ),
        if (age != null) ...[
          const SizedBox(width: KiroTokens.gutterXs),
          Text('· $age',
              maxLines: 1,
              style:
                  KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant)),
        ],
      ],
    );
  }
}

/// "Rate this series": five star buttons (the viewer's own vote lit in
/// `tertiary`), then the newest comment, which opens the comments.
class KiroRateCard extends StatelessWidget {
  const KiroRateCard({
    super.key,
    required this.title,
    required this.rating,
    required this.onRate,
    required this.latest,
    required this.loadingComments,
    required this.onOpenComments,
  });

  final String title;
  final RatingSummary rating;
  final ValueChanged<int> onRate;
  final AnimeComment? latest;
  final bool loadingComments;
  final VoidCallback onOpenComments;

  static ValueKey<String> starKey(int i) => ValueKey('detail-rate-star:$i');

  @override
  Widget build(BuildContext context) {
    final mine = rating.myScore ?? 0;
    final stars = Semantics(
      container: true,
      label: 'Rate $title',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Semantics(
              button: true,
              selected: i <= mine,
              label: i == 1 ? 'Rate 1 star' : 'Rate $i stars',
              excludeSemantics: true,
              child: GestureDetector(
                key: starKey(i),
                behavior: HitTestBehavior.opaque,
                onTap: () => onRate(i),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    i <= mine ? Icons.star : Icons.star_border,
                    size: 20,
                    color: i <= mine ? KiroTokens.tertiary : KiroTokens.outline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    const heading = Text('Rate this series', style: KiroText.titleMd);
    return Semantics(
      container: true,
      label: 'Rate and comments',
      child: KiroDetailCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(builder: (context, c) {
              final painter = TextPainter(
                text: const TextSpan(
                    text: 'Rate this series', style: KiroText.titleMd),
                textDirection: TextDirection.ltr,
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              final fits = painter.width + KiroTokens.gutterSm + 5 * 44 - 12 <=
                  c.maxWidth;
              painter.dispose();
              if (fits) {
                return Row(
                  children: [
                    const Expanded(child: heading),
                    // The last star's glyph 2 from the edge, as drawn: its
                    // hit box runs into the card's padding.
                    Transform.translate(
                        offset: const Offset(12, 0), child: stars),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  Transform.translate(
                      offset: const Offset(-12, 0), child: stars),
                ],
              );
            }),
            const SizedBox(height: KiroTokens.gutterMd),
            _CommentPreview(
              latest: latest,
              loading: loadingComments,
              onTap: onOpenComments,
            ),
          ],
        ),
      ),
    );
  }
}

class _CommentPreview extends StatelessWidget {
  const _CommentPreview(
      {required this.latest, required this.loading, required this.onTap});
  final AnimeComment? latest;
  final bool loading;
  final VoidCallback onTap;

  static const previewKey = ValueKey('detail-comment-preview');

  @override
  Widget build(BuildContext context) {
    final c = latest;
    final Widget body;
    if (loading) {
      // The shape of a comment: avatar, byline, a line of text. Same height,
      // so the card does not grow when the comment arrives.
      body = const Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KiroSkeleton(
                width: 28,
                height: 28,
                radius: BorderRadius.all(Radius.circular(14)),
                border: false),
            SizedBox(width: KiroTokens.gutterSm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KiroTextSkeleton(lineHeight: 18, widthFactor: 0.45),
                  SizedBox(height: 2),
                  KiroTextSkeleton(lineHeight: 18, widthFactor: 0.85),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (c == null) {
      body = Expanded(
        child: Text(
          'No comments yet — start the conversation.',
          style: KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant),
        ),
      );
    } else {
      body = Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KiroCommentByline(comment: c),
            const SizedBox(height: 2),
            Text(
              c.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    return Semantics(
      button: true,
      label: c == null ? 'Open comments' : 'Latest comment, open comments',
      child: GestureDetector(
        key: previewKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.all(KiroTokens.gutterSm),
          decoration: BoxDecoration(
            color: KiroTokens.surfaceContainerLow,
            borderRadius: KiroTokens.borderSm,
            border: Border.all(
                color: KiroTokens.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topLeft,
                children: [...previous, if (current != null) current],
              ),
              child: Row(
                key: ValueKey<Object>(
                    loading ? 'loading' : (c == null ? 'none' : c.id)),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c != null) ...[
                    KiroAvatar(name: c.displayName, photoUrl: c.photoUrl),
                    const SizedBox(width: KiroTokens.gutterSm),
                  ],
                  body,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The facts the header has no room for, label then value, in a card.
/// Producers stay tappable: each opens search, as before.
class KiroDetailsCard extends StatelessWidget {
  const KiroDetailsCard(
      {super.key, required this.facts, required this.producers});
  final List<(String, String)> facts;
  final List<String> producers;

  @override
  Widget build(BuildContext context) {
    final valueStyle = KiroText.bodyMd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const KiroDetailHeading('Details'),
        const SizedBox(height: KiroTokens.gutterSm),
        KiroDetailCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (label, value) in facts)
                _FactRow(label: label, value: Text(value, style: valueStyle)),
              if (producers.isNotEmpty)
                _FactRow(
                  label: 'Producers',
                  value: GenreListWidget(
                    maxLines: null,
                    genreList: [for (final p in producers) Genres(name: p)],
                    style: valueStyle,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.label, required this.value});
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KiroTokens.gutterXs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(label,
                  style: KiroText.bodySm
                      .copyWith(color: KiroTokens.onSurfaceVariant)),
            ),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }
}

/// The countdown to the next episode, when a date is known.
class KiroNextEpisodeCard extends StatelessWidget {
  const KiroNextEpisodeCard({super.key, required this.episode});
  final Episode episode;

  @override
  Widget build(BuildContext context) {
    final end = int.tryParse(episode.episodeLink ?? '') ?? 0;
    return KiroDetailCard(
      child: Row(
        children: [
          const Icon(Icons.schedule, size: 20, color: KiroTokens.tertiary),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('NEXT EPISODE',
                    style:
                        KiroText.labelSm.copyWith(color: KiroTokens.tertiary)),
                Text(
                  episode.title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.titleMd,
                ),
              ],
            ),
          ),
          const SizedBox(width: KiroTokens.gutterSm),
          CountdownTimer(
            endTime: end * 1000,
            textStyle: KiroText.labelLg.copyWith(
                color: KiroTokens.onSurface, fontFeatures: KiroText.tabular),
          ),
        ],
      ),
    );
  }
}
