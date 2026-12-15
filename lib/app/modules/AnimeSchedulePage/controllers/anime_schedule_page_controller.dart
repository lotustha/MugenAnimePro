import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/model/new_airing_module.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

class AnimeSchedulePageController extends GetxController {
  final RxList<NewAiringModel> newAiringModelList = <NewAiringModel>[].obs;
  final ApiServiceProvider apiServiceProvider = Get.find<ApiServiceProvider>();
  final RxBool isLoading = false.obs;
  DateTime selectedDate = DateTime.now();
  int formatDate =
      DateTime.parse(DateFormat("yyyy-MM-dd").format(DateTime.now()))
          .millisecondsSinceEpoch;

  void getAiring(int formatDate) async {
    isLoading.value = true;
    List<NewAiringModel> airingModelList =
        await apiServiceProvider.fetchAniListAiring(formatDate);
    newAiringModelList.value = airingModelList;
    isLoading.value = false;
  }

  void resetSelectedDate() {
    selectedDate = DateTime.now();
    formatDate = DateTime.parse(DateFormat("yyyy-MM-dd").format(DateTime.now()))
        .millisecondsSinceEpoch;
    getAiring(formatDate);
  }

  @override
  void onInit() {
    super.onInit();
    getAiring(formatDate); // Load data on init
  }

  getSmallAnimeDetails(NewAiringModel newAiringModelList) async {
    Get.defaultDialog(
        title: 'Loading',
        barrierDismissible: false,
        content: CircularProgressIndicator());
    List<SmallAnimeDetail> smallAnimeDetailList = await apiServiceProvider
        .getSearchAnimeList(page: 1, query: '${newAiringModelList.title}');
    Get.back();
    if (smallAnimeDetailList.isNotEmpty) {
      Get.to(() => AnimeDetailView(),
          binding: AnimeDetailBinding(), arguments: smallAnimeDetailList.first);
    } else {
      AppNotice.show(
        title: "Sorry",
        message: "We don't have that Anime",
      );
    }
  }
}
