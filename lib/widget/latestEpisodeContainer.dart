import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shimmer/shimmer.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/modules/view-more/bindings/view_more_binding.dart';
import 'package:suraj_anime/app/modules/view-more/views/view_more_view.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/bindings/watch_anime_history_binding.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

/// Swaps the open detail page for [item]'s: drops the current detail
/// controller, pops the page, then opens the new one a second later.
void replaceAnimeDetail(SmallAnimeDetail item) {
  Get.delete<AnimeDetailController>(force: true);
  Get.back();
  Future.delayed(const Duration(seconds: 1), () {
    Get.to(
      () => AnimeDetailView(),
      binding: AnimeDetailBinding(),
      arguments: item,
    );
  });
}

class LatestEpisodeContainer extends StatelessWidget {
  const LatestEpisodeContainer(
      {super.key,
      required this.animeList,
      this.title = 'Latest Episode',
      this.showMore = true,
      this.dropViewAndOpen = false,
      this.link,
      this.isManga = false});

  final List<SmallAnimeDetail> animeList;
  final String title;
  final String? link;
  final bool showMore;
  final bool dropViewAndOpen;
  final bool isManga;

  /// Height of the header row. An [IconButton] is 48 tall regardless of the
  /// title's font size, so this is a constant rather than a measurement.
  static const double _headerHeight = 48;

  /// Title + type/duration block under each poster.
  static const double _captionHeight = 43;

  @override
  Widget build(BuildContext context) {
    final cardWidth = context.posterCardWidth;

    // Derived, not the old hard-coded 360: on a tablet the taller poster would
    // otherwise be squeezed into the phone's row height and overflow.
    final rowHeight =
        _headerHeight + 10 + posterHeightFor(cardWidth) + 4 + _captionHeight;

    return Container(
      height: rowHeight,
      margin: EdgeInsets.only(top: 10),
      padding: EdgeInsets.only(left: context.isTabletLayout ? 20 : 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                    fontSize: context.isTabletLayout ? 22 : 20,
                    color: AppColors.text,
                    fontWeight: FontWeight.bold),
              ),
              Spacer(),
              if (showMore && link != null)
                IconButton(
                  onPressed: () {
                    Get.to(
                        () => link == "/watched-history"
                            ? WatchAnimeHistoryView()
                            : ViewMoreView(),
                        binding: link == "/watched-history"
                            ? WatchAnimeHistoryBinding()
                            : ViewMoreBinding(),
                        arguments: [title, link, false]);
                  },
                  icon: Icon(
                    Icons.arrow_forward_ios,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          SizedBox(
            height: 10,
          ),
          Expanded(
            child: animeList.isEmpty
                ? buildShimmerLoading(context, isManga: isManga)
                : episodeList(context, isManga: isManga),
          )
        ],
      ),
    );
  }

  Widget episodeList(BuildContext context, {bool isManga = false}) {
    final cardWidth = context.posterCardWidth;
    final posterHeight = posterHeightFor(cardWidth);
    // The old 400x570 decode caps were tuned to the 180x255 phone card (~2.2x).
    // Scaling by the same factor keeps larger cards from decoding at native
    // resolution while leaving the phone numbers untouched.
    final decodeScale = cardWidth / 180;

    return ListView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: animeList.length,
      itemBuilder: (context, index) {
        return Container(
          width: cardWidth,
          margin: EdgeInsets.only(right: context.posterCardGap),
          child: InkWell(
            splashColor: AppColors.actionSoft,
            onTap: () {
              if (dropViewAndOpen) {
                replaceAnimeDetail(animeList[index]);
              } else {
                Get.to(
                  () => AnimeDetailView(),
                  binding: AnimeDetailBinding(),
                  arguments: animeList[index],
                );
              }
            },
            child: Column(
              children: [
                SizedBox(
                  width: cardWidth,
                  height: posterHeight,
                  child: Stack(
                    children: [
                      Container(
                        width: cardWidth,
                        height: posterHeight,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          image: DecorationImage(
                            // Decode to roughly the slot size instead of the
                            // poster's native resolution. Without this every
                            // card decodes and holds a full-size bitmap, which
                            // is the bulk of the image-decode churn while these
                            // rows scroll.
                            image: posterImage(
                              animeList[index].imageUrl,
                              width: (400 * decodeScale).round(),
                              height: (570 * decodeScale).round(),
                            ),
                            fit: BoxFit.cover,
                          ),
                          // What shows until the poster has loaded.
                          color: AppColors.surface,
                        ),
                      ),
                      Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          padding: EdgeInsets.all(10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.start,
                            children: [
                              if (animeList[index].ageRating != null &&
                                  animeList[index].ageRating != '')
                                CircleAvatar(
                                  radius: 14,
                                  // A scrim over the poster, as the poster
                                  // badge has; the accent is not a fill.
                                  backgroundColor: AppColors.background
                                      .withValues(alpha: 0.9),
                                  child: FittedBox(
                                    fit: BoxFit.fill,
                                    child: Padding(
                                      padding: const EdgeInsets.all(8.0),
                                      child: Text(
                                        '${animeList[index].ageRating}',
                                        style: TextStyle(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              Spacer(),
                              SizedBox()
                            ],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: 100,
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              gradient: LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    AppColors.darkBackground
                                        .withValues(alpha: .9),
                                  ],
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter)),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          padding: EdgeInsets.all(10),
                          child: FittedBox(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.start,
                              children: [
                                if (animeList[index].dubCount != null)
                                  Icon(
                                    Icons.headset,
                                    // White over the poster's fade, as are the counts beside.
                                    color: AppColors.onPrimary,
                                    size: 16,
                                  ),
                                if (animeList[index].dubCount != null)
                                  Text(
                                    '${animeList[index].dubCount}',
                                    style: TextStyle(
                                      fontFamily: kDisplayFont,
                                      fontSize: 16,
                                      color: AppColors.onPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                if (animeList[index].dubCount != null)
                                  SizedBox(
                                    width: 10,
                                  ),
                                if (animeList[index].subCount > 0)
                                  Icon(
                                    Icons.subtitles,
                                    color: AppColors.onPrimary,
                                    size: 16,
                                  ),
                                if (animeList[index].subCount > 0)
                                  Text(
                                    '${animeList[index].subCount}',
                                    style: TextStyle(
                                      fontFamily: kDisplayFont,
                                      fontSize: 16,
                                      color: AppColors.onPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                if (animeList[index].episodeCount != null)
                                  SizedBox(
                                    width: 10,
                                  ),
                                if (animeList[index].episodeCount != null)
                                  Icon(
                                    Icons.tv,
                                    color: AppColors.onPrimary,
                                    size: 16,
                                  ),
                                if (animeList[index].episodeCount != null)
                                  Text(
                                    '${animeList[index].episodeCount}',
                                    style: TextStyle(
                                      fontFamily: kDisplayFont,
                                      fontSize: 16,
                                      color: AppColors.onPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 4,
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      animeList[index].title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (isManga == false && animeList[index].duration != null)
                      FittedBox(
                        child: Row(
                          children: [
                            Text(
                              '${animeList[index].type}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.text,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(
                              width: 10,
                            ),
                            CircleAvatar(
                              radius: 3,
                              backgroundColor: AppColors.textFaint,
                            ),
                            SizedBox(
                              width: 10,
                            ),
                            if (animeList[index].duration != null)
                              Text(
                                '${animeList[index].duration}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.text,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget buildShimmerLoading(BuildContext context, {bool isManga = false}) {
    // Must track the real card exactly, or the shelf visibly reflows the
    // moment data arrives.
    final cardWidth = context.posterCardWidth;
    final posterHeight = posterHeightFor(cardWidth);

    return ListView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: 5,
      itemBuilder: (context, index) {
        return Container(
          width: cardWidth,
          margin: EdgeInsets.only(right: context.posterCardGap),
          child: InkWell(
            splashColor: AppColors.actionSoft,
            onTap: () {},
            child: Column(
              children: [
                SizedBox(
                  width: cardWidth,
                  height: posterHeight,
                  child: Stack(
                    children: [
                      Container(
                        width: cardWidth,
                        height: posterHeight,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          // What shows until the poster has loaded.
                          color: AppColors.surface,
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          padding: EdgeInsets.all(10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.headset,
                                color: AppColors.textFaint,
                                size: 16,
                              ),
                              Text(
                                '?',
                                style: TextStyle(
                                  fontFamily: kDisplayFont,
                                  fontSize: 16,
                                  color: AppColors.textFaint,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(
                                width: 10,
                              ),
                              Icon(
                                Icons.subtitles,
                                color: AppColors.textFaint,
                                size: 16,
                              ),
                              Text(
                                '?',
                                style: TextStyle(
                                  fontFamily: kDisplayFont,
                                  fontSize: 16,
                                  color: AppColors.textFaint,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(
                                width: 10,
                              ),
                              Icon(
                                Icons.tv,
                                color: AppColors.textFaint,
                                size: 16,
                              ),
                              Text(
                                '?',
                                style: TextStyle(
                                  fontFamily: kDisplayFont,
                                  fontSize: 16,
                                  color: AppColors.textFaint,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 5,
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Shimmer.fromColors(
                      baseColor: AppColors.surface,
                      highlightColor: AppColors.surfaceElevated,
                      child: Container(
                        height: 14,
                        width: 80,
                        color: AppColors.surface,
                      ),
                    ),
                    SizedBox(
                      height: 5,
                    ),
                    Row(
                      children: [
                        Shimmer.fromColors(
                          baseColor: AppColors.surface,
                          highlightColor: AppColors.surfaceElevated,
                          child: Container(
                            height: 12,
                            width: 30,
                            color: AppColors.surface,
                          ),
                        ),
                        SizedBox(
                          width: 10,
                        ),
                        CircleAvatar(
                          radius: 3,
                          backgroundColor: AppColors.textFaint,
                        ),
                        SizedBox(
                          width: 10,
                        ),
                        Shimmer.fromColors(
                          baseColor: AppColors.surface,
                          highlightColor: AppColors.surfaceElevated,
                          child: Container(
                            height: 12,
                            width: 15,
                            color: AppColors.surface,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
