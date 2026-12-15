import 'package:get/get.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';

class WatchPartyBinding extends Bindings {
  @override
  void dependencies() {
    if (!Get.isRegistered<WatchPartyService>()) {
      Get.lazyPut<WatchPartyService>(() => WatchPartyService(), fenix: true);
    }
    // NOT fenix: the watch page runs this binding by hand on every mount and
    // deletes the controller on close, so nothing needs a resurrecting
    // builder -- and one would break hosting. `attachParty` swaps in a
    // controller carrying the just-created party's id via delete + put; GetX
    // keeps a fenix builder alive across delete and drops a put while the
    // key exists, which left hosts polling partyId=0 ("Reconnecting").
    Get.lazyPut<WatchPartyController>(() => WatchPartyController());
  }
}
