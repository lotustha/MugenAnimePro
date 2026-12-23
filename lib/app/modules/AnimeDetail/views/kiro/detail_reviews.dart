import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_header.dart'
    show detailCount;
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_overview.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// The Reviews summary: "4.3 / 5", "Based on 2,306 ratings", and the
/// comment count at the right.
class KiroReviewSummary extends StatelessWidget {
  const KiroReviewSummary(
      {super.key, required this.rating, required this.comments});
  final RatingSummary rating;
  final int comments;

  @override
  Widget build(BuildContext context) {
    final shown = shouldShowAverage(rating.count);
    final headline =
        shown ? '${rating.average.toStringAsFixed(1)} / 5' : 'Not rated yet';
    final basis = rating.count <= 0
        ? 'Be the first to rate'
        : rating.count == 1
            ? 'Based on 1 rating'
            : 'Based on ${detailCount(rating.count)} ratings';
    return KiroDetailCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(headline,
                    style: KiroText.headlineMd
                        .copyWith(fontFeatures: KiroText.tabular)),
                Text(basis,
                    style: KiroText.bodySm.copyWith(
                        color: KiroTokens.onSurfaceVariant,
                        fontFeatures: KiroText.tabular)),
              ],
            ),
          ),
          const SizedBox(width: KiroTokens.gutterSm),
          Text(
            comments == 1 ? '1 COMMENT' : '${detailCount(comments)} COMMENTS',
            style: KiroText.labelSm.copyWith(
                color: KiroTokens.tertiary, fontFeatures: KiroText.tabular),
          ),
        ],
      ),
    );
  }
}

/// One comment as a card: initials, name and age, then the comment in
/// body-md. Tapping opens the full thread, where replies and reactions are.
class KiroCommentCard extends StatelessWidget {
  const KiroCommentCard(
      {super.key, required this.comment, required this.onTap});
  final AnimeComment comment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    return Semantics(
      button: true,
      label: '${c.displayName}: ${c.body}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: KiroDetailCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KiroAvatar(name: c.displayName, photoUrl: c.photoUrl, size: 32),
              const SizedBox(width: KiroTokens.gutterSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KiroCommentByline(comment: c),
                    const SizedBox(height: KiroTokens.gutterXs),
                    Text(
                      c.body,
                      maxLines: 8,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.bodyMd
                          .copyWith(color: KiroTokens.onSurfaceVariant),
                    ),
                    if (c.replyCount > 0) ...[
                      const SizedBox(height: KiroTokens.gutterXs),
                      Text(
                        c.replyCount == 1
                            ? '1 reply'
                            : '${c.replyCount} replies',
                        style: KiroText.labelMd
                            .copyWith(color: KiroTokens.primary),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A comment card while the first page loads.
class KiroCommentSkeleton extends StatelessWidget {
  const KiroCommentSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const KiroDetailCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KiroSkeleton(
              width: 32,
              height: 32,
              radius: BorderRadius.all(Radius.circular(16)),
              border: false),
          SizedBox(width: KiroTokens.gutterSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KiroTextSkeleton(lineHeight: 16, widthFactor: 0.4),
                SizedBox(height: KiroTokens.gutterXs),
                KiroTextSkeleton(lineHeight: 20, widthFactor: 0.9),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
