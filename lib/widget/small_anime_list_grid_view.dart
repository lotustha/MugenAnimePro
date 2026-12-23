import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

class SmallAnimeListGridView extends StatelessWidget {
  const SmallAnimeListGridView({
    super.key,
    required this.animeList,
    required this.width,
    required this.height,
    required this.isManga,
    this.showBadges = false,
  });

  final List<SmallAnimeDetail> animeList;
  final double width;
  final double height;
  final bool isManga;

  /// Catalogue badge on each poster (listings that mix both catalogues).
  final bool showBadges;

  @override
  Widget build(BuildContext context) {
    return PosterGrid(
      items: animeList,
      showBadges: showBadges,
      shrinkWrap: true,
      physics: const BouncingScrollPhysics(),
      onTap: (i) => Get.to(() => AnimeDetailView(),
          binding: AnimeDetailBinding(), arguments: i),
    );
  }
}
