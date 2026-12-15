import 'package:get/get.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

class WatchAnimeHistoryController extends GetxController {
  final LocalStorageService localStorageService =
      Get.find<LocalStorageService>();
  RxList<SmallAnimeDetail> watchHistoryList = <SmallAnimeDetail>[].obs;

  @override
  void onInit() {
    super.onInit();
  }
}
