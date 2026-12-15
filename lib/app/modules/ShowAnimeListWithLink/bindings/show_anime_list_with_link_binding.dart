import 'package:get/get.dart';

import '../controllers/show_anime_list_with_link_controller.dart';

class ShowAnimeListWithLinkBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<ShowAnimeListWithLinkController>(
      () => ShowAnimeListWithLinkController(),
    );
  }
}
