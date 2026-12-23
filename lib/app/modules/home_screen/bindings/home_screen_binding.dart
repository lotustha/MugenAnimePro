import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/AnimeSchedulePage/controllers/anime_schedule_page_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/controllers/small_anime_list_grid_controller.dart';
import 'package:suraj_anime/app/modules/manga_home/bindings/manga_home_binding.dart';
import 'package:suraj_anime/app/modules/news/bindings/news_binding.dart';
import 'package:suraj_anime/app/modules/settings/controllers/settings_controller.dart';
import 'package:suraj_anime/app/modules/wallpapers/bindings/wallpapers_binding.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';

import '../../../utils/utils.dart';
import '../controllers/home_screen_controller.dart';

class HomeScreenBinding extends Bindings {
  @override
  void dependencies() {
    // fenix: Home's shelves look this up on every rebuild; a consumed lazyPut factory made that throw for anyone
    // who came back to the home tab after a teardown (145 fatals a week).
    Get.lazyPut<HiAnimeHomeController>(
      () => HiAnimeHomeController(),
      fenix: true,
    );

    // The Manga tab renders inside this route; its controller is created
    // the first time the tab is opened.
    MangaHomeBinding().dependencies();

    // News and Wallpapers render inside this route too. Registering is all
    // this does: each controller is created, and asks the server for its
    // first page, the first time its tab is opened, and never for a tab the
    // server config has switched off.
    NewsBinding().dependencies();
    WallpapersBinding().dependencies();

    Get.lazyPut<SmallAnimeListGridController>(
      () => SmallAnimeListGridController(),
    );
    Get.lazyPut<AnimeSchedulePageController>(
      () => AnimeSchedulePageController(),
    );

    Get.lazyPut<HomeScreenController>(
      () => HomeScreenController(),
    );
    Get.lazyPut<Utils>(() => Utils());
    Get.lazyPut<SettingsController>(
      () => SettingsController(),
    );
    // The party shelf lives on the home TAB, which renders inside this
    // route -- HiAnimeHomeBinding never runs for it (that route is never
    // pushed), which is exactly how the shelf shipped invisible. Register
    // here, where the tab actually mounts.
    if (!Get.isRegistered<WatchPartyService>()) {
      Get.lazyPut<WatchPartyService>(() => WatchPartyService(), fenix: true);
    }
    Get.lazyPut<WatchPartyListController>(() => WatchPartyListController(),
        fenix: true);
  }
}
