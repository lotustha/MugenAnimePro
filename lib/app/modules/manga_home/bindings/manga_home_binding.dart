import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';

class MangaHomeBinding extends Bindings {
  @override
  void dependencies() {
    // fenix: the Manga tab and the MANGA_HOME_PAGE route both find it; a
    // consumed lazyPut factory would throw on the way back.
    Get.lazyPut<MangaHomeController>(() => MangaHomeController(), fenix: true);
  }
}
