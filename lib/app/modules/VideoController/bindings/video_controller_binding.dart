import 'package:get/get.dart';

import '../controllers/video_controller_controller.dart';

class VideoControllerBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<VideoControllerController>(
      () => VideoControllerController(),
    );
  }
}
