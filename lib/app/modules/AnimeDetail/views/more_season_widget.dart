import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/theme/app_color.dart';

class MoreSeasonsWidget extends StatelessWidget {
  const MoreSeasonsWidget({super.key, required this.seasonList});

  final List<Season> seasonList;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 200,
      margin: EdgeInsets.only(top: 10, bottom: 10),
      padding: EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'More Seasons',
            style: TextStyle(
                fontSize: 20,
                color: AppColors.text,
                fontWeight: FontWeight.bold),
          ),
          SizedBox(
            height: 10,
          ),
          Expanded(
            child: seasonList.isEmpty
                ? SizedBox()
                : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: seasonList.length,
                    itemBuilder: (_, index) => buildInkWell(seasonList[index])),
          )
        ],
      ),
    );
  }

  InkWell buildInkWell(Season season) {
    return InkWell(
      splashColor: AppColors.actionSoft,
      onTap: () {
        Get.delete<AnimeDetailController>(force: true);
        Get.back();
        Future.delayed(const Duration(seconds: 1), () {
          Get.to(
            () => AnimeDetailView(),
            binding: AnimeDetailBinding(),
            arguments: SmallAnimeDetail(
                title: season.title ?? '',
                imageUrl: season.image ?? '',
                detailUrl: season.link ?? '',
                subCount: 0),
          );
        });
      },
      child: Container(
        width: 100,
        height: 200,
        margin: EdgeInsets.only(right: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          image: DecorationImage(
            image: CachedNetworkImageProvider(
              season.image ?? '',
            ),
            fit: BoxFit.cover,
          ),
          // Shows until the poster has loaded: a surface, not the accent.
          color: AppColors.surface,
        ),
      ),
    );
  }
}
