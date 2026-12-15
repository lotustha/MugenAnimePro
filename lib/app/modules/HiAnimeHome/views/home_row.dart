import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_preview_sheet.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Home's names for the shared poster metrics.
///
/// Inside the redesign ([KiroScope]) a poster is the mock's 3:4, as tall as
/// the shared row poster and a little wider.
Size homePosterSize(BuildContext context) {
  final size = posterSize(context);
  if (!KiroScope.of(context)) return size;
  return Size((size.height * 3 / 4).roundToDouble(), size.height);
}

/// Room under a row poster for its title: [kHomeCaptionHeight], or inside the
/// redesign its 4 + one title-md line at the system text size.
double homeCaptionHeight(BuildContext context) {
  if (!KiroScope.of(context)) return kHomeCaptionHeight;
  final line = MediaQuery.textScalerOf(context).scale(15) * 20 / 15;
  return math.max(kHomeCaptionHeight, (4 + line).ceilToDouble());
}

const double kHomePosterGap = kPosterGap;
const double kHomeCaptionHeight = kPosterCaptionHeight;

/// A titled horizontal row of posters. Renders nothing when [cards] is empty.
class HomeRow extends StatelessWidget {
  const HomeRow({
    super.key,
    required this.title,
    required this.cards,
    required this.showBadges,
    this.onSeeAll,
  });

  final String title;
  final List<MixedCard> cards;

  /// Show language badges on the posters (the `All` filter).
  final bool showBadges;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    final size = homePosterSize(context);
    // The page gutter, so the title, "See all" and the first poster line up
    // with every other shelf: 24 on a tablet, 16 on a phone.
    final pad = pageGutter(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(left: pad, right: pad - 12),
            child: SectionHeader(title: title, onSeeAll: onSeeAll),
          ),
          SizedBox(
            height: size.height + homeCaptionHeight(context),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: cards.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(right: kHomePosterGap),
                child: HomePosterCard(
                  card: cards[i],
                  showBadges: showBadges,
                  width: size.width,
                  height: size.height,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One poster: art, optional badges bottom-left, one-line title below. Tapping
/// opens the preview sheet.
class HomePosterCard extends StatelessWidget {
  const HomePosterCard({
    super.key,
    required this.card,
    required this.showBadges,
    required this.width,
    required this.height,
    this.overlay,
  });

  final MixedCard card;
  final bool showBadges;
  final double width;
  final double height;

  /// Drawn over the art, under the badge (e.g. Top 10's rank).
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final item = card.primary;
    return PosterCard(
      imageUrl: item.imageUrl,
      title: item.title,
      width: width,
      height: height,
      badge: showBadges ? HomeBadges(card: card) : null,
      overlay: overlay,
      onTap: () => showHomePreview(card),
    );
  }
}

/// The language badge(s) of a card: one, or both for a dual card.
class HomeBadges extends StatelessWidget {
  const HomeBadges({super.key, required this.card});
  final MixedCard card;

  @override
  Widget build(BuildContext context) {
    final items = <SmallAnimeDetail>[
      card.primary,
      if (card.other != null) card.other!,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          LanguageBadge(catalogueOfItem(items[i])),
        ],
      ],
    );
  }
}
