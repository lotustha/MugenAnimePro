import 'package:get/get.dart';

import '../controllers/offline_player_controller.dart';

class OfflinePlayerBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<OfflinePlayerController>(() => OfflinePlayerController(),
        fenix: true);
  }
}
