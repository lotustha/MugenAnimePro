import 'package:get/get.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

class ShowAllMyListController extends GetxController {
  String appBarTitle = Get.arguments[0];
  List<SmallAnimeDetail> animeList = Get.arguments[1];
  bool isManga = Get.arguments[2];

  final count = 0.obs;

  @override
  void onInit() {
    super.onInit();
  }

  @override
  void onReady() {
    super.onReady();
  }

  @override
  void onClose() {
    super.onClose();
  }

  void increment() => count.value++;
}
