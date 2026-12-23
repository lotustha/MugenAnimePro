import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/manga_history/controllers/manga_history_controller.dart';

class MangaHistoryBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<MangaHistoryController>(() => MangaHistoryController(),
        fenix: true);
  }
}
