import 'dart:async';

import 'package:get/get.dart';
import 'package:suraj_anime/app/data/adblock/adblock_service.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/mugen_api_service.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/modules/home_screen/controllers/home_screen_controller.dart';
import 'package:suraj_anime/app/modules/login/controllers/login_controller.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

class InitialBinding extends Bindings {
  @override
  void dependencies() {
    Get.put<ApiServiceProvider>(ApiServiceProvider(), permanent: true);
    // The two catalogues (Hindi, anikoto Sub/Dub) behind one door.
    Get.put<Catalogue>(Catalogue(), permanent: true);
    // Which catalogue(s) Home shows: All | Sub/Dub | Hindi.
    Get.put<HomeFilter>(HomeFilter(), permanent: true);
    Get.lazyPut<GlobalSettingsProvider>(() => GlobalSettingsProvider());
    Get.lazyPut<AuthServiceProvider>(() => AuthServiceProvider());
    Get.lazyPut<LoginController>(() => LoginController());
    Get.lazyPut<HomeScreenController>(() => HomeScreenController());
    Get.put(MugenApiService());
    // News posts and wallpapers. Lazy: nothing is built or fetched until one
    // of those tabs is first shown.
    Get.lazyPut<MugenContentApi>(() => MugenContentApi(), fenix: true);
    // The ad-blocker response: ad-health telemetry, the "Ads are blocked"
    // screen's config and our own promos. Before AdsService, which reports to
    // it. permanent: the telemetry queue and the config cache live all session.
    Get.put(AdblockService(app: kPlayPackage), permanent: true);
    // AdsService initializes AdMob only when serverConfig.showAds is true.
    Get.put(AdsService());
    // Play Billing for VIP — permanent: the purchase stream must survive
    // navigation (Play can deliver purchase updates at any point, including
    // next launch for slow payment methods).
    Get.put(BillingService(), permanent: true);
    // permanent: the service's only state is an in-memory summary cache, and
    // that cache is what keeps star rows from flashing empty every time a detail
    // page is reopened. Letting GetX dispose it on route teardown would put a
    // request behind every single page open for no visible benefit.
    Get.put(RatingService(), permanent: true);
    Get.put(RecommendationService(), permanent: true);
    Get.put(CommentService(), permanent: true);
    // permanent: an active download must survive navigation, and the loopback
    // media server it owns backs any offline playback in progress.
    final downloads = Get.put(DownloadService(), permanent: true);
    // Manga: Suraj's own /manga/* API (after ApiServiceProvider, whose client
    // it uses) and the device-local reader state.
    Get.put(MangaApi(), permanent: true);
    Get.put(MangaLocal(), permanent: true);
    // permanent: the chapter download queue must survive navigation.
    Get.put(MangaDownloads(), permanent: true);
    // permanent: decides online vs offline home before the splash leaves,
    // and keeps watching the network for the rest of the session.
    final offline = Get.put(OfflineModeService(), permanent: true);
    // History written while offline could not reach the server; send it the
    // moment the network is back rather than waiting for the next change.
    offline.addReconnectListener(() {
      if (Get.isRegistered<LocalStorageService>()) {
        Get.find<LocalStorageService>().flushPendingSync();
      }
    });
    // A launch with no network learned nothing about which titles are 18+:
    // the backend's list, and the downloads kept from before the app knew.
    // Both ask again now, and neither does anything once it has its answer.
    offline.addReconnectListener(() {
      unawaited(AdultTitles.instance.refreshFromServer());
      unawaited(downloads.backfillAdultFlags());
    });
  }
}
