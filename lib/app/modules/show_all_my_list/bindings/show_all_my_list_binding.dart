import 'package:get/get.dart';

import '../controllers/show_all_my_list_controller.dart';

class ShowAllMyListBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<ShowAllMyListController>(
      () => ShowAllMyListController(),
    );
  }
}
