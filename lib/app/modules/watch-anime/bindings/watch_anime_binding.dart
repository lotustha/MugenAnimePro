import 'package:get/get.dart';

import '../controllers/watch_anime_controller.dart';

class WatchAnimeBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<WatchAnimeController>(() => WatchAnimeController());
  }
}
