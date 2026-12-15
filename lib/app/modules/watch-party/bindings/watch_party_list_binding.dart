import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';

/// Binding for the View-all watch parties page.
///
/// The controller is normally already alive from `HomeScreenBinding` (the
/// home strip reads it), in which case this `lazyPut` is a no-op and the
/// page shares the strip's list. It matters only when the route is reached
/// with no home screen underneath (a deep link, a cold restart onto it).
class WatchPartyListBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<WatchPartyListController>(() => WatchPartyListController(),
        fenix: true);
  }
}
