import 'package:get/get.dart';

import '../controllers/filter_anime_controller.dart';

class FilterAnimeBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<FilterAnimeController>(
      () => FilterAnimeController(),
    );
  }
}
