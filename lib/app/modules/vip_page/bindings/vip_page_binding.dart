import 'package:get/get.dart';

import '../controllers/vip_page_controller.dart';

class VipPageBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<VipPageController>(() => VipPageController());
  }
}
