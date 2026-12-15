import 'package:get/get.dart';

import '../controllers/small_anime_list_grid_controller.dart';

class SmallAnimeListGridBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<SmallAnimeListGridController>(
      () => SmallAnimeListGridController(),
    );
  }
}
