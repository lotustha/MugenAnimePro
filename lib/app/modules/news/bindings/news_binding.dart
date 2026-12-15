import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';

class NewsBinding extends Bindings {
  @override
  void dependencies() {
    // fenix: the News tab is built lazily and can be torn down and shown
    // again; a consumed lazyPut factory would throw on the way back.
    Get.lazyPut<NewsController>(() => NewsController(), fenix: true);
  }
}
