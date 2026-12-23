import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

const int kTop10Count = 10;

/// "Top 10" row: laid out like every other shelf (the first poster at the
/// page gutter, [kHomePosterGap] between posters), each poster carrying its
/// rank as a large numeral in its bottom-left corner over a scrim.
///
/// The rank used to stand to the left of its poster, outside it, which put
/// the first poster ~46 dp past the gutter and every poster off the grid of
/// the shelves around it.
class HomeTop10Row extends StatelessWidget {
  const HomeTop10Row({
    super.key,
    required this.items,
    required this.showBadges,
    this.title = 'Top 10 this week',
  });

  final List<SmallAnimeDetail> items;
  final bool showBadges;
  final String title;

  @override
  Widget build(BuildContext context) {
    final top = items.take(kTop10Count).toList(growable: false);
    if (top.isEmpty) return const SizedBox.shrink();
    final size = homePosterSize(context);
    final pad = pageGutter(context);
    final style = _numeralStyle(size.height * 0.4, KiroScope.of(context));
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(left: pad),
            child: SectionHeader(title: title),
          ),
          SizedBox(
            height: size.height + homeCaptionHeight(context),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: top.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(right: kHomePosterGap),
                child: HomePosterCard(
                  card: MixedCard(top[i]),
                  showBadges: showBadges,
                  width: size.width,
                  height: size.height,
                  overlay: _RankOverlay(rank: i + 1, style: style),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A filled numeral with a soft shadow, in Space Grotesk inside the
/// redesign; the scrim under it keeps it readable over any art.
TextStyle _numeralStyle(double fontSize, [bool kiro = false]) => TextStyle(
      fontFamily: kiro ? KiroTokens.displayFont : kDisplayFont,
      fontSize: fontSize,
      height: 1,
      fontWeight: FontWeight.w900,
      letterSpacing: -2,
      color: kiro ? KiroTokens.onSurface : Colors.white,
      shadows: const [Shadow(color: Color(0xB3000000), blurRadius: 8)],
    );

/// The bottom scrim and the rank in the poster's bottom-left corner.
class _RankOverlay extends StatelessWidget {
  const _RankOverlay({required this.rank, required this.style});
  final int rank;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.55, 1],
                colors: [Color(0x00000000), Color(0xCC000000)],
              ),
            ),
          ),
          Positioned(
            left: 6,
            bottom: 4,
            child: _Numeral(rank: rank, style: style),
          ),
        ],
      ),
    );
  }
}

/// The rank, announced as "Rank n".
class _Numeral extends StatelessWidget {
  const _Numeral({required this.rank, required this.style});
  final int rank;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Rank $rank',
      excludeSemantics: true,
      // Sized to the poster, which does not grow with the text size.
      child: Text('$rank',
          maxLines: 1,
          softWrap: false,
          textScaler: TextScaler.noScaling,
          style: style),
    );
  }
}
