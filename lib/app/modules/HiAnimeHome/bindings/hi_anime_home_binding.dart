import 'package:get/get.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';

import '../controllers/hi_anime_home_controller.dart';

class HiAnimeHomeBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<HiAnimeHomeController>(
      () => HiAnimeHomeController(),
    );
    // Guarded the same way WatchPartyBinding registers it: whichever binding
    // runs first (home, or a party room opened via a deep link) owns it.
    if (!Get.isRegistered<WatchPartyService>()) {
      Get.lazyPut<WatchPartyService>(() => WatchPartyService(), fenix: true);
    }
    // fenix: true -- the home tab's binding runs again every time this route
    // is pushed, and the shelf's list controller needs to survive being
    // navigated away from and back to like every other controller in this
    // app (see CLAUDE.md's GetX binding convention).
    Get.lazyPut<WatchPartyListController>(() => WatchPartyListController(),
        fenix: true);
  }
}
