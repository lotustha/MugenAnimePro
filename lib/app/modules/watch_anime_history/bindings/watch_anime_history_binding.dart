import 'package:get/get.dart';

import '../controllers/watch_anime_history_controller.dart';

class WatchAnimeHistoryBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<WatchAnimeHistoryController>(
      () => WatchAnimeHistoryController(),
    );
  }
}
