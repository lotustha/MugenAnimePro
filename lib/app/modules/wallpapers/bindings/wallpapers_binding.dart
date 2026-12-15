import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';

class WallpapersBinding extends Bindings {
  @override
  void dependencies() {
    // fenix: the Wallpapers tab is built lazily and can be torn down and
    // shown again; a consumed lazyPut factory would throw on the way back.
    Get.lazyPut<WallpapersController>(() => WallpapersController(),
        fenix: true);
  }
}
