import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/bindings/watch_anime_history_binding.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/app/modules/vip_page/bindings/vip_page_binding.dart';
import 'package:suraj_anime/app/modules/vip_page/views/vip_page_view.dart';

import '../modules/AnimeDetail/bindings/anime_detail_binding.dart';
import '../modules/AnimeDetail/views/anime_detail_view.dart';
import '../modules/AnimeSchedulePage/bindings/anime_schedule_page_binding.dart';
import '../modules/AnimeSchedulePage/views/anime_schedule_page_view.dart';
import '../modules/HiAnimeHome/bindings/hi_anime_home_binding.dart';
import '../modules/HiAnimeHome/views/hi_anime_home_view.dart';
import '../modules/ShowAnimeListWithLink/bindings/show_anime_list_with_link_binding.dart';
import '../modules/ShowAnimeListWithLink/views/show_anime_list_with_link_view.dart';
import '../modules/VideoController/bindings/video_controller_binding.dart';
import '../modules/VideoController/views/video_controller_view.dart';
import '../modules/filterAnime/bindings/filter_anime_binding.dart';
import '../modules/filterAnime/views/filter_anime_view.dart';
import '../modules/home_screen/bindings/home_screen_binding.dart';
import '../modules/home_screen/views/home_shell.dart';
import '../modules/login/bindings/login_binding.dart';
import '../modules/login/views/create_account_view.dart';
import '../modules/login/views/login_view.dart';
import '../modules/notification/bindings/notification_binding.dart';
import '../modules/notification/views/notification_view.dart';
import '../modules/onboarding/bindings/onboarding_binding.dart';
import '../modules/onboarding/views/onboarding_view.dart';
import '../modules/preferred_language/views/preferred_language_view.dart';
import '../modules/splash/bindings/splash_binding.dart';
import '../modules/splash/views/splash_view.dart';
import '../modules/manga_detail/bindings/manga_detail_binding.dart';
import '../modules/manga_detail/views/manga_detail_view.dart';
import '../modules/manga_downloads/bindings/manga_downloads_binding.dart';
import '../modules/manga_downloads/views/manga_downloads_view.dart';
import '../modules/manga_history/bindings/manga_history_binding.dart';
import '../modules/manga_history/views/manga_history_view.dart';
import '../modules/manga_home/bindings/manga_home_binding.dart';
import '../modules/manga_home/views/manga_browse_view.dart';
import '../modules/manga_home/views/manga_home_view.dart';
import '../modules/manga_reader/bindings/manga_reader_binding.dart';
import '../modules/manga_reader/views/manga_reader_view.dart';
import '../modules/news/views/news_detail_view.dart';
import '../modules/search/bindings/search_binding.dart';
import '../modules/search/views/search_view.dart';
import '../modules/settings/bindings/settings_binding.dart';
import '../modules/settings/views/settings_view.dart';
import '../modules/show_all_my_list/bindings/show_all_my_list_binding.dart';
import '../modules/show_all_my_list/views/show_all_my_list_view.dart';
import '../modules/video_page/bindings/video_page_binding.dart';
import '../modules/video_page/views/video_page_view.dart';
import '../modules/view-more/bindings/view_more_binding.dart';
import '../modules/view-more/views/view_more_view.dart';
import '../modules/downloads/bindings/downloads_binding.dart';
import '../modules/downloads/views/downloads_view.dart';
import '../modules/watch-party/bindings/watch_party_list_binding.dart';
import '../modules/watch-party/views/party_room_view.dart';
import '../modules/watch-party/views/watch_party_list_view.dart';
import '../modules/offline-player/bindings/offline_player_binding.dart';
import '../modules/offline-player/views/offline_player_view.dart';
import '../modules/watch-anime/bindings/watch_anime_binding.dart';
import '../modules/watch-anime/views/watch_anime_view.dart';
import '../modules/wallpapers/views/wallpaper_preview_view.dart';

part 'app_routes.dart';

class AppPages {
  AppPages._();

  static get INITIAL => Routes.HOME_SCREEN;

  static final routes = [
    GetPage(
      name: _Paths.SPLASH,
      page: () => const SplashView(),
      binding: SplashBinding(),
      transition: Transition.fadeIn,
      transitionDuration: const Duration(milliseconds: 450),
    ),
    GetPage(
      name: _Paths.LOGIN,
      page: () => const LoginView(),
      binding: LoginBinding(),
    ),
    GetPage(
      name: _Paths.CREATE_ACCOUNT,
      page: () => const CreateAccountView(),
      binding: LoginBinding(),
    ),
    GetPage(
      name: _Paths.ONBOARDING,
      page: () => const OnboardingView(),
      binding: OnboardingBinding(),
    ),
    GetPage(
      name: _Paths.PREFERRED_LANGUAGE,
      page: () => const PreferredLanguageView(),
    ),
    GetPage(
      name: _Paths.SETTINGS,
      page: () => const SettingsView(),
      binding: SettingsBinding(),
    ),
    GetPage(
      name: _Paths.HOME_SCREEN,
      // The online home, or the offline one built from downloads.
      page: () => const HomeShell(),
      binding: HomeScreenBinding(),
    ),
    GetPage(
      name: _Paths.VIDEO_PAGE,
      page: () => const VideoPageView(),
      binding: VideoPageBinding(),
    ),
    GetPage(
      name: _Paths.WATCH_ANIME,
      page: () => WatchAnimeView(),
      binding: WatchAnimeBinding(),
    ),
    GetPage(
      name: _Paths.HI_ANIME_HOME,
      page: () => HiAnimeHomeView(),
      binding: HiAnimeHomeBinding(),
    ),
    GetPage(
      name: _Paths.ANIME_DETAIL,
      page: () => AnimeDetailView(),
      binding: AnimeDetailBinding(),
    ),
    GetPage(
      name: _Paths.WATCH_ANIME_HISTORY,
      page: () => WatchAnimeHistoryView(),
      binding: WatchAnimeHistoryBinding(),
    ),
    GetPage(
      name: _Paths.SEARCH,
      page: () => const SearchViewPage(),
      binding: SearchBinding(),
    ),
    GetPage(
      name: _Paths.VIEW_MORE,
      page: () => const ViewMoreView(),
      binding: ViewMoreBinding(),
    ),
    GetPage(
      name: _Paths.ANIME_SCHEDULE_PAGE,
      page: () => const AnimeSchedulePageView(),
      binding: AnimeSchedulePageBinding(),
    ),
    GetPage(
      name: _Paths.VIDEO_CONTROLLER,
      page: () => VideoControllerView(),
      binding: VideoControllerBinding(),
    ),
    GetPage(
      name: _Paths.FILTER_ANIME,
      page: () => const FilterAnimeView(),
      binding: FilterAnimeBinding(),
    ),
    GetPage(
      name: _Paths.NOTIFICATION,
      page: () => NotificationScreen(),
      binding: NotificationBinding(),
    ),
    GetPage(
      name: _Paths.SHOW_ALL_MY_LIST,
      page: () => const ShowAllMyListView(),
      binding: ShowAllMyListBinding(),
    ),
    GetPage(
      name: _Paths.SHOW_ANIME_LIST_WITH_LINK,
      page: () => const ShowAnimeListWithLinkView(),
      binding: ShowAnimeListWithLinkBinding(),
    ),
    GetPage(
      name: _Paths.MANGA_HOME_PAGE,
      page: () => const MangaHomeView(),
      binding: MangaHomeBinding(),
    ),
    GetPage(
      name: _Paths.MANGA_BROWSE,
      page: () => const MangaBrowseView(),
    ),
    GetPage(
      name: _Paths.MANGA_DOWNLOADS,
      page: () => const MangaDownloadsView(),
      binding: MangaDownloadsBinding(),
    ),
    GetPage(
      name: _Paths.MANGA_HISTORY,
      page: () => const MangaHistoryView(),
      binding: MangaHistoryBinding(),
    ),
    GetPage(
      name: _Paths.MANGA_DETAIL,
      page: () => const MangaDetailView(),
      binding: MangaDetailBinding(),
    ),
    GetPage(
      name: _Paths.READ_MANGA_PAGE,
      page: () => const MangaReaderView(),
      binding: MangaReaderBinding(),
    ),
    GetPage(
        name: _Paths.VIP_PAGE,
        page: () => const VipPageView(),
        binding: VipPageBinding()),
    GetPage(
        name: _Paths.DOWNLOADS,
        page: () => const DownloadsView(),
        binding: DownloadsBinding()),
    GetPage(
        name: _Paths.OFFLINE_PLAYER,
        page: () => const OfflinePlayerView(),
        binding: OfflinePlayerBinding()),
    GetPage(
        name: _Paths.WATCH_PARTIES,
        page: () => const WatchPartyListView(),
        binding: WatchPartyListBinding()),
    // Members' party page (player + room only). Same binding and argument
    // list as WATCH_ANIME, so WatchAnimeController is reused unchanged and
    // only the view differs; hosts keep the full watch page.
    GetPage(
        name: _Paths.PARTY_ROOM,
        page: () => const PartyRoomView(),
        binding: WatchAnimeBinding()),
    // No binding: the page owns its controller. An article opened from a link
    // inside another article is a second page of this type, and a controller
    // found through Get would be the first page's.
    GetPage(name: _Paths.NEWS_DETAIL, page: () => const NewsDetailView()),
    // No binding here either: the preview owns its controller and its
    // player. Its argument is the grid's wallpaper.
    GetPage(
        name: _Paths.WALLPAPER_PREVIEW,
        page: () => const WallpaperPreviewView()),
  ];
}
