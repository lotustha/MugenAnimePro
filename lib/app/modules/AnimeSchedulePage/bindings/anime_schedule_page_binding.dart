import 'package:get/get.dart';

import '../controllers/anime_schedule_page_controller.dart';

class AnimeSchedulePageBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<AnimeSchedulePageController>(
      () => AnimeSchedulePageController(),
    );
  }
}
