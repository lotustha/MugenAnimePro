import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/mugen_api_service.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/model/catalog_app.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/hi_anime_home_view.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/small_anime_list_grid_view.dart';
import 'package:suraj_anime/app/modules/home_screen/bindings/home_screen_binding.dart';
import 'package:suraj_anime/app/modules/home_screen/controllers/home_screen_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/home_screen/views/app_bottom_nav.dart';
import 'package:suraj_anime/app/modules/home_screen/views/home_screen_view.dart';
import 'package:suraj_anime/app/modules/home_screen/views/lazy_indexed_stack.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_view.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';
import 'package:suraj_anime/app/modules/news/views/news_view.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/modules/settings/controllers/settings_controller.dart';
import 'package:suraj_anime/app/modules/settings/views/settings_view.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpapers_view.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';
import 'package:suraj_anime/app/views/views/profile_avatar.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'content/content_test_support.dart';
import 'content/fake_content_api.dart';
import 'manga/fake_manga_api.dart';

// ---- Stand-ins for what the shell's own pages reach for. The pages are the
// real ones; only the services behind them (Firebase, the network) are not.

class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  RxList<SmallAnimeDetail> myWatchedHistoryList = <SmallAnimeDetail>[].obs;
  @override
  RxInt appOpeningCount = 1.obs;
  @override
  final RxBool didDisplayInAppReview = true.obs;

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) =>
      myAnimeList.any((a) => a.title == anime.title);

  @override
  void reArrangeAnimeList() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettings extends GetxService implements GlobalSettingsProvider {
  @override
  final Rx<Anime?> globalMainAnime = Rx<Anime?>(null);
  @override
  final Rx<Episode?> globalAnimeEpisode = Rx<Episode?>(null);
  @override
  final RxDouble globalProgressBar = 0.0.obs;
  @override
  final Rx<SmallAnimeDetail?> globalShortAnimeDetail =
      Rx<SmallAnimeDetail?>(null);
  @override
  RxBool globalShowAds = true.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRecs extends GetxService implements RecommendationService {
  @override
  final recommendations = <SmallAnimeDetail>[].obs;

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;
  @override
  final progress = <String, double>{}.obs;
  @override
  final watchProgressRev = 0.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeParties extends GetxController implements WatchPartyListController {
  @override
  final RxBool loading = false.obs;

  @override
  bool get enabled => false;
  @override
  List<WatchParty> get stripParties => const [];
  @override
  Future<void> refreshParties() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSource implements CatalogueSource {
  _FakeSource(this.id, this.feed);

  @override
  final CatalogueId id;
  final HomeFeed feed;

  @override
  Future<HomeFeed> home() async => feed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends GetxController implements SettingsController {
  @override
  Rx<AppSettings> appSettings = AppSettings(
    general: GeneralSettings(
        forcedExternalServer: false, language: 'en', show18PlusContent: false),
    notifications: NotificationSettings(
        newEpisodeAlerts: true, animeRecommendations: true),
    advanced: AdvancedSettings(
        cacheEnabled: true, reportIssues: true, watchHistoryEnabled: true),
  ).obs;
  @override
  final appVersion = '1.0'.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Billing extends GetxService implements BillingService {
  @override
  final storeAvailable = false.obs;
  @override
  String get vipTeaser => 'Every episode unlocked, no ads';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Profile extends GetxController implements ProfileController {
  @override
  final profileRevision = 0.obs;
  @override
  final loadingStats = false.obs;
  @override
  final stats = const ProfileStats().obs;
  @override
  User? get user => null;
  @override
  int get favouriteCount => 0;
  @override
  int get historyCount => 0;
  @override
  String get displayName => 'Tester';
  @override
  String? get photoUrl => null;
  @override
  String? get email => null;
  @override
  String? get uid => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends GetxService implements AuthServiceProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mugen extends GetxService implements MugenApiService {
  @override
  Future<List<CatalogApp>> getCatalogApps() async => const [];
  @override
  Future<List<MugenStreamMessage>> getInAppMessages() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _c(String title, CatalogueId id) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: id == CatalogueId.hindi
        ? '/series/${title.toLowerCase()}/'
        : '/anikoto/${title.toLowerCase()}',
    subCount: 1,
    source: id.key);

List<SmallAnimeDetail> _row(String prefix, CatalogueId id, int n) =>
    [for (var i = 0; i < n; i++) _c('$prefix$i', id)];

const _noWallpapers = [
  HomeTab.home,
  HomeTab.manga,
  HomeTab.news,
  HomeTab.myList,
];

/// A page that counts how often it is built and whether it was disposed.
class _Counting extends StatefulWidget {
  const _Counting(this.name, this.log);

  final String name;
  final List<String> log;

  @override
  State<_Counting> createState() => _CountingState();
}

class _CountingState extends State<_Counting> {
  @override
  void initState() {
    super.initState();
    widget.log.add('init ${widget.name}');
  }

  @override
  void dispose() {
    widget.log.add('dispose ${widget.name}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.log.add('build ${widget.name}');
    return Text(widget.name, textDirection: TextDirection.ltr);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_home_shell').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    // The default box: the one the cached serverConfig lives in.
    await GetStorage.init();
    // The app's body font. In the test font every glyph is one em wide,
    // which no page of the shell is laid out for at phone width.
    final mulish = FontLoader('Mulish');
    for (final f in ['Regular', 'Bold']) {
      mulish.addFont(rootBundle.load('assets/fonts/Mulish-$f.ttf'));
    }
    await mulish.load();
    // The redesign's faces (Home, the bottom bar).
    final instrument = FontLoader('Instrument Sans');
    for (final f in ['Regular', 'SemiBold']) {
      instrument.addFont(rootBundle
          .load('assets/fonts/InstrumentSans/InstrumentSans-$f.ttf'));
    }
    await instrument.load();
    final grotesk = FontLoader('Space Grotesk')
      ..addFont(rootBundle
          .load('assets/fonts/SpaceGrotesk/SpaceGrotesk-SemiBold.ttf'));
    await grotesk.load();
  });

  setUp(() {
    Get.reset();
    GetStorage().remove('serverConfig');
  });
  tearDown(Get.reset);

  group('tabs', () {
    test('both on: every tab, in the enum order', () {
      expect(enabledHomeTabs(news: true, wallpapers: true), HomeTab.values);
      expect(HomeTab.values, [
        HomeTab.home,
        HomeTab.manga,
        HomeTab.news,
        HomeTab.wallpapers,
        HomeTab.myList,
      ]);
    });

    test('Wallpapers off: My List is the fourth', () {
      expect(enabledHomeTabs(news: true, wallpapers: false), _noWallpapers);
    });

    test('News off: Wallpapers is the third', () {
      expect(enabledHomeTabs(news: false, wallpapers: true), [
        HomeTab.home,
        HomeTab.manga,
        HomeTab.wallpapers,
        HomeTab.myList,
      ]);
    });

    test('both off: the three tabs the app had before', () {
      expect(enabledHomeTabs(news: false, wallpapers: false),
          [HomeTab.home, HomeTab.manga, HomeTab.myList]);
    });

    test('labels and icons of the five destinations', () {
      expect([for (final t in HomeTab.values) homeDestinationOf(t).label],
          ['Home', 'Manga', 'News', 'Wallpapers', 'My List']);
      expect([
        for (final t in HomeTab.values) homeDestinationOf(t).icon
      ], [
        Icons.home_outlined,
        Icons.menu_book_outlined,
        Icons.newspaper_outlined,
        Icons.wallpaper_outlined,
        Icons.bookmark_border,
      ]);
      // The redesign's glyphs, filled when selected.
      expect([
        for (final t in HomeTab.values) homeDestinationOf(t).active
      ], [
        Icons.home,
        Icons.menu_book,
        Icons.newspaper,
        Icons.wallpaper,
        Icons.bookmark,
      ]);
    });
  });

  group('homeTabsFromConfig', () {
    test('no cached config: all five tabs', () {
      expect(GetStorage().read('serverConfig'), isNull);
      expect(homeTabsFromConfig(), HomeTab.values);
    });

    test('a cached config with neither field: all five tabs', () {
      GetStorage().write(
          'serverConfig',
          ServerConfig.empty().toJson()
            ..remove('newsEnabled')
            ..remove('wallpapersEnabled'));
      expect(homeTabsFromConfig(), HomeTab.values);
    });

    test('wallpapersEnabled: false in the cached config drops Wallpapers', () {
      GetStorage().write('serverConfig', {'wallpapersEnabled': false});
      expect(homeTabsFromConfig(), _noWallpapers);
    });

    test('newsEnabled: false in the cached config drops News', () {
      GetStorage().write('serverConfig', {'newsEnabled': false});
      expect(homeTabsFromConfig(), [
        HomeTab.home,
        HomeTab.manga,
        HomeTab.wallpapers,
        HomeTab.myList,
      ]);
    });

    test('both false: three tabs', () {
      GetStorage().write(
          'serverConfig', {'newsEnabled': false, 'wallpapersEnabled': false});
      expect(
          homeTabsFromConfig(), [HomeTab.home, HomeTab.manga, HomeTab.myList]);
    });

    test('a cached value that is not a config: all five, no throw', () {
      for (final junk in <Object>[
        'not a map',
        7,
        <int>[1, 2]
      ]) {
        GetStorage().write('serverConfig', junk);
        expect(homeTabsFromConfig(), HomeTab.values, reason: '$junk');
      }
    });
  });

  group('HomeScreenController', () {
    test('positions come from its own list of tabs', () {
      final c = HomeScreenController(tabs: _noWallpapers);
      expect(c.tabs, _noWallpapers);
      expect(c.indexOf(HomeTab.home), 0);
      expect(c.indexOf(HomeTab.manga), 1);
      expect(c.indexOf(HomeTab.news), 2);
      expect(c.indexOf(HomeTab.myList), 3);
      expect(c.indexOf(HomeTab.wallpapers), -1);
    });

    test('show() switches to a tab that is on', () {
      final c = HomeScreenController(tabs: _noWallpapers);
      expect(c.currentIndex.value, 0);
      expect(c.show(HomeTab.news), isTrue);
      expect(c.currentIndex.value, 2);
      expect(c.show(HomeTab.myList), isTrue);
      expect(c.currentIndex.value, 3);
    });

    test('show() of a tab that is off returns false and stays put', () {
      final c = HomeScreenController(tabs: _noWallpapers);
      c.show(HomeTab.news);
      expect(c.show(HomeTab.wallpapers), isFalse);
      expect(c.currentIndex.value, 2);
    });

    test('changePage still takes a page index', () {
      final c = HomeScreenController(tabs: HomeTab.values);
      c.changePage(c.indexOf(HomeTab.myList));
      expect(c.currentIndex.value, 4);
      expect(c.indexOf(HomeTab.myList), 4);
    });

    test('with no tabs given it reads the cached config, once', () {
      GetStorage().write('serverConfig', {'wallpapersEnabled': false});
      final c = HomeScreenController();
      expect(c.tabs, _noWallpapers);
      // A flag that changes later applies from the next launch.
      GetStorage().remove('serverConfig');
      expect(c.tabs, _noWallpapers);
      expect(c.indexOf(HomeTab.myList), 3);
      expect(HomeScreenController().tabs, HomeTab.values);
    });

    test('the list of tabs cannot be changed from outside', () {
      final given = [...HomeTab.values];
      final c = HomeScreenController(tabs: given);
      given.remove(HomeTab.news);
      expect(c.tabs, HomeTab.values);
      expect(() => c.tabs.removeLast(), throwsUnsupportedError);
    });
  });

  group('LazyIndexedStack', () {
    late List<int> calls;
    late List<String> log;

    Widget stack(int index, {Set<int> lazy = const {1, 2}}) => Directionality(
          textDirection: TextDirection.ltr,
          child: LazyIndexedStack(
            index: index,
            lazy: lazy,
            builders: [
              for (var i = 0; i < 3; i++)
                (_) {
                  calls[i]++;
                  // Not const: a new widget each time the builder runs, the
                  // way `HiAnimeHomeView()` is.
                  return _Counting('page$i', log);
                },
            ],
          ),
        );

    setUp(() {
      calls = [0, 0, 0];
      log = [];
    });

    int builds(String name) => log.where((e) => e == 'build $name').length;

    testWidgets('a lazy page is not built until it is first shown',
        (tester) async {
      await tester.pumpWidget(stack(0));
      expect(calls, [1, 0, 0]);
      expect(find.text('page0'), findsOneWidget);
      expect(find.byType(_Counting, skipOffstage: false), findsOneWidget);
      // The places of the two lazy pages are held by empty boxes.
      final indexed = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexed.index, 0);
      expect(indexed.children, hasLength(3));
      expect(indexed.children[1], isA<SizedBox>());
      expect(indexed.children[2], isA<SizedBox>());

      await tester.pumpWidget(stack(2));
      expect(calls, [1, 0, 1]);
      expect(find.text('page2'), findsOneWidget);
      expect(find.text('page1', skipOffstage: false), findsNothing);
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 2);
    });

    testWidgets('a page that was shown is kept when another is shown',
        (tester) async {
      await tester.pumpWidget(stack(0));
      await tester.pumpWidget(stack(2));
      Finder page2() => find.ancestor(
          of: find.text('page2', skipOffstage: false),
          matching: find.byType(_Counting, skipOffstage: false));
      final state2 = tester.state(page2());
      await tester.pumpWidget(stack(0));
      // Offstage, still mounted, the same State.
      expect(find.text('page2'), findsNothing);
      expect(find.text('page2', skipOffstage: false), findsOneWidget);
      expect(identical(tester.state(page2()), state2), isTrue);
      expect(state2.mounted, isTrue);
      expect(log, isNot(contains('dispose page2')));
    });

    testWidgets('0 → 2 → 0 → 2: each builder ran once and no page was rebuilt',
        (tester) async {
      await tester.pumpWidget(stack(0));
      final page0 = tester.widget(find.byType(_Counting));
      await tester.pumpWidget(stack(2));
      await tester.pumpWidget(stack(0));
      await tester.pumpWidget(stack(2));
      expect(calls, [1, 0, 1]);
      // The switches handed Flutter the identical widgets, so neither page
      // was built a second time.
      expect(builds('page0'), 1);
      expect(builds('page2'), 1);
      expect(log.where((e) => e.startsWith('init')), hasLength(2));
      expect(log.where((e) => e.startsWith('dispose')), isEmpty);
      await tester.pumpWidget(stack(0));
      expect(identical(tester.widget(find.byType(_Counting)), page0), isTrue);
    });

    testWidgets('a page that is not lazy is built at once and kept',
        (tester) async {
      await tester.pumpWidget(stack(0, lazy: const {1}));
      expect(calls, [1, 0, 1]);
      expect(find.text('page2', skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(stack(1, lazy: const {1}));
      expect(calls, [1, 1, 1]);
      await tester.pumpWidget(stack(2, lazy: const {1}));
      await tester.pumpWidget(stack(1, lazy: const {1}));
      expect(calls, [1, 1, 1]);
      expect(builds('page0'), 1);
      expect(builds('page1'), 1);
      expect(builds('page2'), 1);
    });

    testWidgets('a lazy page shown first is built first', (tester) async {
      await tester.pumpWidget(stack(1));
      expect(calls, [1, 1, 0]);
      expect(find.text('page1'), findsOneWidget);
    });

    testWidgets('a rebuild from above builds nothing again', (tester) async {
      await tester.pumpWidget(stack(0));
      await tester.pumpWidget(stack(0));
      await tester.pumpWidget(stack(0));
      expect(calls, [1, 0, 0]);
      expect(builds('page0'), 1);
    });
  });

  group('the shell', () {
    late FakeContentApi content;
    late _FakeStorage storage;
    var n = 0;

    /// Everything the shell's pages look up, then the real binding. The
    /// fakes, and the shell's controller with the [tabs] under test, go in
    /// first: `lazyPut` leaves what is already registered alone.
    ///
    /// With [shelves] off Home's catalogues answer with nothing, so Home has
    /// no poster shelves.
    Future<HomeScreenController> register(
      WidgetTester tester, {
      List<HomeTab> tabs = HomeTab.values,
      bool shelves = true,
    }) async {
      // Real file IO: it never completes inside the test's fake-async zone.
      final name = 'home_shell_${n++}';
      late final GetStorage box;
      await tester.runAsync(() async {
        await GetStorage.init(name);
        box = GetStorage(name);
        await box.erase();
      });
      content = FakeContentApi();
      Get.put<MugenContentApi>(content);
      Get.put<MangaApi>(FakeMangaApi());
      final filter = Get.put(HomeFilter(box: box));
      storage = Get.put<LocalStorageService>(_FakeStorage()) as _FakeStorage;
      Get.put<GlobalSettingsProvider>(_FakeSettings());
      Get.put<RecommendationService>(_FakeRecs());
      Get.put<DownloadService>(_FakeDownloads());
      Get.put<WatchPartyListController>(_FakeParties());
      Get.put<SettingsController>(_Settings());
      Get.put<BillingService>(_Billing());
      Get.put<ProfileController>(_Profile());
      Get.put<AuthServiceProvider>(_Auth());
      Get.put<MugenApiService>(_Mugen());
      final per = shelves ? 3 : 0;
      final sub = _FakeSource(CatalogueId.anikoto, [
        _row('spot', CatalogueId.anikoto, per),
        _row('srec', CatalogueId.anikoto, per),
        _row('sadd', CatalogueId.anikoto, per),
        [],
      ]);
      final hin = _FakeSource(CatalogueId.hindi, [
        _row('trend', CatalogueId.hindi, per),
        _row('hrec', CatalogueId.hindi, per),
        _row('cart', CatalogueId.hindi, per),
        _row('mov', CatalogueId.hindi, per),
      ]);
      final home = HiAnimeHomeController(
        bestFetcher: (w) async => _row('best$w', CatalogueId.hindi, per),
        sourceOf: (id) => id == CatalogueId.anikoto ? sub : hin,
        filter: filter,
        box: box,
      );
      Get.put(home);
      await tester.runAsync(home.refreshHome);
      final controller = Get.put(HomeScreenController(tabs: tabs));
      HomeScreenBinding().dependencies();
      return controller;
    }

    Future<HomeScreenController> pumpShell(
      WidgetTester tester, {
      List<HomeTab> tabs = HomeTab.values,
      Size size = const Size(360, 800),
      double textScale = 1.0,
      bool shelves = true,
    }) async {
      useFakeImages();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      addTearDown(tester.view.reset);
      final controller = await register(tester, tabs: tabs, shelves: shelves);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const HomeScreenView(),
      ));
      await tester.pump();
      await tester.pump();
      return controller;
    }

    Future<void> go(WidgetTester tester, void Function() change) async {
      change();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Finder any(Type type) => find.byType(type, skipOffstage: false);
    Finder barItems() => find.descendant(
        of: find.byType(AppBottomNav), matching: find.byType(InkResponse));
    Finder inBar(String label) => find.descendant(
        of: find.byType(AppBottomNav), matching: find.text(label));

    testWidgets(
        'the binding prepares the News and Wallpapers controllers and asks '
        'for nothing', (tester) async {
      await register(tester);
      expect(Get.isPrepared<NewsController>(), isTrue);
      expect(Get.isPrepared<WallpapersController>(), isTrue);
      expect(Get.isPrepared<MangaHomeController>(), isTrue);
      expect(Get.isRegistered<NewsController>(), isTrue);
      expect(content.postCalls, isEmpty);
      expect(content.wallpaperCalls, isEmpty);
      expect(content.detailCalls, isEmpty);
      // A frame, so what this test registered is ready before it is reset.
      await tester.pumpWidget(const SizedBox());
      expect(content.postCalls, isEmpty);
      expect(content.wallpaperCalls, isEmpty);
    });

    testWidgets(
        'at launch Home, My List and Settings are built and the three '
        'lazy tabs are not', (tester) async {
      final c = await pumpShell(tester);
      expect(c.currentIndex.value, c.indexOf(HomeTab.home));
      expect(find.byType(HiAnimeHomeView), findsOneWidget);
      expect(any(SmallAnimeListGridView), findsOneWidget);
      expect(any(SettingsView), findsOneWidget);
      expect(any(MangaHomeView), findsNothing);
      expect(any(NewsView), findsNothing);
      expect(any(WallpapersView), findsNothing);
      // Nothing was made for them and nothing was asked of the server.
      expect(Get.isPrepared<NewsController>(), isTrue);
      expect(Get.isPrepared<WallpapersController>(), isTrue);
      expect(Get.isPrepared<MangaHomeController>(), isTrue);
      expect(content.postCalls, isEmpty);
      expect(content.wallpaperCalls, isEmpty);

      // One stack: the enabled tabs, then Settings, which no item selects.
      final stack = tester.widget<LazyIndexedStack>(any(LazyIndexedStack));
      expect(stack.builders, hasLength(6));
      expect(stack.lazy, {1, 2, 3});
      expect(stack.index, 0);

      expect(barItems(), findsNWidgets(5));
      for (final l in ['Home', 'Manga', 'News', 'Wallpapers', 'My List']) {
        expect(inBar(l), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('all five: showing News builds it and loads page 1 once',
        (tester) async {
      content.postPagesTotal = 1;
      final c = await pumpShell(tester);
      content.postPages = {
        1: [postFixture(1), postFixture(2)]
      };
      late bool shown;
      await go(tester, () => shown = c.show(HomeTab.news));
      expect(shown, isTrue);
      expect(c.currentIndex.value, 2);
      expect(find.byType(NewsView), findsOneWidget);
      expect(tester.widget<NewsView>(find.byType(NewsView)).embedded, isTrue);
      expect(content.postCalls, [1]);
      expect(content.wallpaperCalls, isEmpty);
      expect(any(WallpapersView), findsNothing);
      expect(find.text('Post 1'), findsOneWidget);
      // The bar follows: News is the selected item.
      expect(find.byIcon(Icons.newspaper), findsOneWidget);
      expect(tester.getCenter(find.byKey(const ValueKey('navMarker'))).dx,
          closeTo(tester.getCenter(inBar('News')).dx, 1));
      // The list ends clear of the bar, counted once.
      expect(
          tester
              .getSize(find.byKey(const ValueKey('news-bottom-spacer'),
                  skipOffstage: false))
              .height,
          kBottomNavHeight + 24 + 16);

      // Away and back: the page is kept, and asks for nothing more.
      await go(tester, () => c.show(HomeTab.home));
      expect(find.byType(NewsView), findsNothing);
      expect(any(NewsView), findsOneWidget);
      await go(tester, () => c.show(HomeTab.news));
      expect(content.postCalls, [1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'coming back to the News tab a quarter of an hour later loads page 1 '
        'again; sooner, and on other tabs, nothing is asked', (tester) async {
      var clock = DateTime(2026, 12, 6, 9);
      Get.lazyPut<NewsController>(() => NewsController(now: () => clock));
      final c = await pumpShell(tester);
      content.postPages = {
        1: [postFixture(1), postFixture(2)]
      };
      await go(tester, () => c.show(HomeTab.news));
      expect(content.postCalls, [1]);

      clock = clock.add(const Duration(minutes: 5));
      await go(tester, () => c.show(HomeTab.home));
      await go(tester, () => c.show(HomeTab.news));
      expect(content.postCalls, [1]);

      clock = clock.add(const Duration(minutes: 20));
      await go(tester, () => c.show(HomeTab.home));
      await go(tester, () => c.show(HomeTab.myList));
      expect(content.postCalls, [1]);
      content.postPages = {
        1: [postFixture(3, title: 'Fresh 3'), postFixture(1)]
      };
      await go(tester, () => c.show(HomeTab.news));
      expect(content.postCalls, [1, 1]);
      expect(find.text('Fresh 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'all five: tapping Wallpapers in the bar builds it and loads '
        'page 1 of All once', (tester) async {
      final c = await pumpShell(tester);
      content.wallpaperPages = {
        null: {
          1: [wallpaperFixture(1), wallpaperFixture(2, pinterest: true)]
        }
      };
      await go(tester, () {});
      await tester.tap(inBar('Wallpapers'));
      await go(tester, () {});
      expect(c.currentIndex.value, c.indexOf(HomeTab.wallpapers));
      expect(c.currentIndex.value, 3);
      expect(find.byType(WallpapersView), findsOneWidget);
      expect(
          tester.widget<WallpapersView>(find.byType(WallpapersView)).embedded,
          isTrue);
      expect(content.wallpaperCalls, [(null, 1)]);
      expect(content.postCalls, isEmpty);
      expect(any(NewsView), findsNothing);
      expect(find.byIcon(Icons.wallpaper), findsOneWidget);

      await tester.tap(inBar('My List'));
      await go(tester, () {});
      expect(c.currentIndex.value, c.indexOf(HomeTab.myList));
      expect(c.currentIndex.value, 4);
      expect(find.byType(SmallAnimeListGridView), findsOneWidget);
      expect(any(WallpapersView), findsOneWidget);
      expect(content.wallpaperCalls, [(null, 1)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Wallpapers off: four items, and no walk through the tabs '
        'ever builds the page', (tester) async {
      final c = await pumpShell(tester, tabs: _noWallpapers);
      expect(barItems(), findsNWidgets(4));
      expect(inBar('Wallpapers'), findsNothing);
      expect(find.byIcon(Icons.wallpaper_outlined), findsNothing);
      for (final l in ['Home', 'Manga', 'News', 'My List']) {
        expect(inBar(l), findsOneWidget);
      }
      final stack = tester.widget<LazyIndexedStack>(any(LazyIndexedStack));
      expect(stack.builders, hasLength(5));
      expect(stack.lazy, {1, 2});

      expect(c.show(HomeTab.wallpapers), isFalse);
      for (final label in ['Manga', 'News', 'My List', 'Home']) {
        await tester.tap(inBar(label));
        await go(tester, () {});
        expect(any(WallpapersView), findsNothing, reason: 'after $label');
      }
      // My List is the fourth item here, and its tap landed on My List.
      await tester.tap(inBar('My List'));
      await go(tester, () {});
      expect(c.currentIndex.value, 3);
      expect(find.byType(SmallAnimeListGridView), findsOneWidget);
      // Settings, the page past the last item.
      await go(tester, () => c.changePage(c.tabs.length));
      expect(find.byType(SettingsView), findsOneWidget);
      expect(find.byKey(const ValueKey('navMarker')), findsNothing);
      expect(any(WallpapersView), findsNothing);

      expect(any(MangaHomeView), findsOneWidget);
      expect(any(NewsView), findsOneWidget);
      expect(content.postCalls, [1]);
      expect(content.wallpaperCalls, isEmpty);
      // Its controller was never made.
      expect(Get.isPrepared<WallpapersController>(), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('both off: the three tabs the app had, nothing asked for',
        (tester) async {
      final c = await pumpShell(tester,
          tabs: const [HomeTab.home, HomeTab.manga, HomeTab.myList]);
      expect(barItems(), findsNWidgets(3));
      await tester.tap(inBar('My List'));
      await go(tester, () {});
      expect(c.currentIndex.value, 2);
      expect(find.byType(SmallAnimeListGridView), findsOneWidget);
      expect(any(NewsView), findsNothing);
      expect(any(WallpapersView), findsNothing);
      expect(content.postCalls, isEmpty);
      expect(content.wallpaperCalls, isEmpty);
    });

    // Android may restart the app when a wallpaper is set from the preview.
    // The shell that comes up then finds the marker the preview left in the
    // app's box (wallpaper_set_resume.dart).
    group('started after a wallpaper was set', () {
      /// Past the notice's four seconds and its way out.
      Future<void> noticeGone(WidgetTester tester) async {
        await tester.pump(const Duration(seconds: 4));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
      }

      testWidgets('a fresh marker: the shell opens on Wallpapers and says so',
          (tester) async {
        WallpaperSetMarker.write(GetStorage(), WallpaperTarget.lock);
        addTearDown(() => GetStorage().remove(WallpaperSetMarker.key));
        final c = await pumpShell(tester);
        await go(tester, () {});

        expect(c.currentIndex.value, c.indexOf(HomeTab.wallpapers));
        expect(find.byType(WallpapersView), findsOneWidget);
        expect(find.text('Wallpaper set'), findsOneWidget);
        expect(find.text('Lock screen'), findsOneWidget);
        expect(GetStorage().hasData(WallpaperSetMarker.key), isFalse);

        await noticeGone(tester);
        expect(find.text('Wallpaper set'), findsNothing);
        expect(c.currentIndex.value, c.indexOf(HomeTab.wallpapers));
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'a fresh marker with Wallpapers switched off: the notice, '
          'and the shell stays on Home', (tester) async {
        WallpaperSetMarker.write(GetStorage(), WallpaperTarget.both);
        addTearDown(() => GetStorage().remove(WallpaperSetMarker.key));
        final c = await pumpShell(tester, tabs: _noWallpapers);
        await go(tester, () {});

        expect(c.currentIndex.value, c.indexOf(HomeTab.home));
        expect(any(WallpapersView), findsNothing);
        expect(find.text('Wallpaper set'), findsOneWidget);
        expect(find.text('Home and lock screen'), findsOneWidget);
        expect(GetStorage().hasData(WallpaperSetMarker.key), isFalse);

        await noticeGone(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('no marker: Home, and no notice', (tester) async {
        expect(GetStorage().hasData(WallpaperSetMarker.key), isFalse);
        final c = await pumpShell(tester);
        await go(tester, () {});

        expect(c.currentIndex.value, c.indexOf(HomeTab.home));
        expect(find.text('Wallpaper set'), findsNothing);
        expect(any(WallpapersView), findsNothing);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a tab switch rebuilds neither Home nor My List nor Settings',
        (tester) async {
      final c = await pumpShell(tester);
      final home = tester.widget(any(HiAnimeHomeView));
      final myList = tester.widget(any(SmallAnimeListGridView));
      final settings = tester.widget(any(SettingsView));
      final homeElement = tester.element(any(HiAnimeHomeView));

      for (final tab in [
        HomeTab.news,
        HomeTab.myList,
        HomeTab.home,
        HomeTab.news,
        HomeTab.home,
      ]) {
        await go(tester, () => c.show(tab));
        // Identical widgets are what makes Flutter skip their rebuild.
        expect(identical(tester.widget(any(HiAnimeHomeView)), home), isTrue,
            reason: 'Home after $tab');
        expect(identical(tester.widget(any(SmallAnimeListGridView)), myList),
            isTrue,
            reason: 'My List after $tab');
        expect(identical(tester.widget(any(SettingsView)), settings), isTrue,
            reason: 'Settings after $tab');
      }
      expect(
          identical(tester.element(any(HiAnimeHomeView)), homeElement), isTrue);
      final news = tester.widget(any(NewsView));
      await go(tester, () => c.show(HomeTab.myList));
      expect(identical(tester.widget(any(NewsView)), news), isTrue);
      expect(content.postCalls, [1]);
    });

    testWidgets(
        "My List's Browse Home goes to Home by name, with Wallpapers "
        'off too', (tester) async {
      final c = await pumpShell(tester, tabs: _noWallpapers);
      expect(storage.myAnimeList, isEmpty);
      await go(tester, () => c.show(HomeTab.myList));
      expect(c.currentIndex.value, 3);
      await tester.tap(find.text('Browse Home'));
      await go(tester, () {});
      expect(c.currentIndex.value, c.indexOf(HomeTab.home));
      expect(find.byType(HiAnimeHomeView), findsOneWidget);
    });

    for (final scale in [1.0, 1.3]) {
      for (final width in [360.0, 320.0]) {
        testWidgets(
            'a ${width.toInt()} dp phone at text scale $scale: five labels in '
            'the bar, none cut, the bar 70 + inset tall', (tester) async {
          // No shelves on Home at 1.3x: its poster cards overflow by a
          // pixel there at some widths (a 23 dp caption in a 22 dp slot),
          // which is the cards' matter and would hide what this test is
          // looking at.
          await pumpShell(tester,
              size: Size(width, 800), textScale: scale, shelves: scale == 1.0);
          expect(tester.takeException(), isNull);
          expect(barItems(), findsNWidgets(5));
          final bar = tester.getRect(find.byType(AppBottomNav));
          expect(bar.height, kBottomNavHeight + 24);
          expect(bar.width, width);
          expect(bar.bottom, 800);
          for (final l in ['Home', 'Manga', 'News', 'Wallpapers', 'My List']) {
            final text = tester.widget<Text>(inBar(l));
            expect(text.overflow, isNull, reason: '$l overflow');
            expect(text.style!.fontSize, 11);
            final cell = tester.getRect(find.ancestor(
                of: inBar(l), matching: find.byType(InkResponse)));
            // The bar keeps 8 at each side.
            expect(cell.width, closeTo((width - 16) / 5, 0.01),
                reason: '$l cell');
            final fitted = tester.getRect(
                find.ancestor(of: inBar(l), matching: find.byType(FittedBox)));
            expect(fitted.left, greaterThanOrEqualTo(cell.left));
            expect(fitted.right, lessThanOrEqualTo(cell.right));
            // The system text size does not reach the label.
            expect(MediaQuery.textScalerOf(tester.element(inBar(l))).scale(11),
                11);
          }
        });
      }
    }

    group('on a tablet', () {
      NavigationRail rail(WidgetTester tester) =>
          tester.widget<NavigationRail>(find.byType(NavigationRail));

      List<String> railLabels(WidgetTester tester) => [
            for (final d in rail(tester).destinations) (d.label as Text).data!,
          ];

      for (final size in const [Size(800, 1280), Size(1280, 800)]) {
        testWidgets(
            '${size.width.toInt()}x${size.height.toInt()} dp: a rail with '
            'the five destinations and no bottom bar', (tester) async {
          final c = await pumpShell(tester, size: size);
          expect(tester.takeException(), isNull);
          expect(find.byType(AppBottomNav), findsNothing);
          expect(find.byType(NavigationRail), findsOneWidget);
          expect(railLabels(tester),
              ['Home', 'Manga', 'News', 'Wallpapers', 'My List']);
          expect([
            for (final d in rail(tester).destinations) (d.icon as Icon).icon
          ], [
            Icons.home_outlined,
            Icons.menu_book_outlined,
            Icons.newspaper_outlined,
            Icons.wallpaper_outlined,
            Icons.bookmark_border,
          ]);
          expect([
            for (final d in rail(tester).destinations)
              (d.selectedIcon as Icon).icon
          ], [
            Icons.home,
            Icons.menu_book,
            Icons.newspaper,
            Icons.wallpaper,
            Icons.bookmark,
          ]);
          expect(rail(tester).selectedIndex, 0);
          expect(rail(tester).backgroundColor, AppColors.background);
          // Every label is on screen, inside the rail and the window.
          final railRect = tester.getRect(find.byType(NavigationRail));
          for (final l in railLabels(tester)) {
            final label = find.descendant(
                of: find.byType(NavigationRail), matching: find.text(l));
            expect(label, findsOneWidget, reason: l);
            final r = tester.getRect(label);
            expect(r.left, greaterThanOrEqualTo(railRect.left), reason: l);
            expect(r.right, lessThanOrEqualTo(railRect.right), reason: l);
            expect(r.bottom, lessThanOrEqualTo(size.height), reason: l);
          }

          // A tap on a destination lands on the tab of that name.
          await tester.tap(find.descendant(
              of: find.byType(NavigationRail),
              matching: find.text('Wallpapers')));
          await go(tester, () {});
          expect(c.currentIndex.value, c.indexOf(HomeTab.wallpapers));
          expect(rail(tester).selectedIndex, 3);
          expect(find.byType(WallpapersView), findsOneWidget);
          expect(content.wallpaperCalls, [(null, 1)]);
          await tester.tap(find.descendant(
              of: find.byType(NavigationRail), matching: find.text('News')));
          await go(tester, () {});
          expect(rail(tester).selectedIndex, 2);
          expect(find.byType(NewsView), findsOneWidget);
          expect(content.postCalls, [1]);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('800x1280 dp at text scale 1.3: the rail still fits',
          (tester) async {
        // No shelves on Home, as in the phone cases at 1.3x.
        await pumpShell(tester,
            size: const Size(800, 1280), textScale: 1.3, shelves: false);
        expect(tester.takeException(), isNull);
        expect(railLabels(tester), hasLength(5));
        final railRect = tester.getRect(find.byType(NavigationRail));
        expect(railRect.height, 1280);
        for (final l in railLabels(tester)) {
          final r = tester.getRect(find.descendant(
              of: find.byType(NavigationRail), matching: find.text(l)));
          expect(r.left, greaterThanOrEqualTo(railRect.left), reason: l);
          expect(r.right, lessThanOrEqualTo(railRect.right), reason: l);
          expect(r.bottom, lessThanOrEqualTo(1280), reason: l);
        }
      });

      testWidgets('the rail is headed by the Mugen Pro mark, not a picture',
          (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, size: const Size(800, 1280), shelves: false);
        Finder inRail(Finder f) =>
            find.descendant(of: find.byType(NavigationRail), matching: f);
        expect(inRail(find.byType(KiroMark)), findsOneWidget);
        // The old logo was an image asset.
        expect(inRail(find.byType(Image)), findsNothing);
        // Nothing beside it spells the name, so the mark carries it.
        expect(inRail(find.bySemanticsLabel('Mugen Pro')), findsOneWidget);
        final railRect = tester.getRect(find.byType(NavigationRail));
        final mark = tester.getRect(inRail(find.byType(KiroMark)));
        expect(mark.center.dx, closeTo(railRect.center.dx, 0.5));
        expect(mark.bottom,
            lessThan(tester.getRect(inRail(find.text('Home'))).top));
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });

      testWidgets(
          'Wallpapers off: four destinations, My List the fourth; '
          'Settings selects none', (tester) async {
        final c = await pumpShell(tester,
            size: const Size(800, 1280), tabs: _noWallpapers);
        expect(railLabels(tester), ['Home', 'Manga', 'News', 'My List']);
        await tester.tap(find.descendant(
            of: find.byType(NavigationRail), matching: find.text('My List')));
        await go(tester, () {});
        expect(c.currentIndex.value, 3);
        expect(rail(tester).selectedIndex, 3);
        expect(find.byType(SmallAnimeListGridView), findsOneWidget);

        await go(tester, () => c.changePage(c.tabs.length));
        expect(rail(tester).selectedIndex, isNull);
        expect(find.byType(SettingsView), findsOneWidget);
        expect(any(WallpapersView), findsNothing);
        expect(tester.takeException(), isNull);
      });

      // ---- The tablet layouts: a Xiaomi Pad 7 held upright (a medium
      // window) and sideways (an expanded one).
      const upright = Size(776, 1242);
      const sideways = Size(1164, 776);

      Finder inRail(Finder f) =>
          find.descendant(of: find.byType(NavigationRail), matching: f);

      /// The profile button at the foot of the rail.
      Finder profile() => inRail(find.bySemanticsLabel('Settings'));

      /// Width of the rail with its labels under the icons: Material's 80,
      /// or its longest label and the 8 the rail keeps at either side of it
      /// (in the test font every letter is a full em, so a label is wider
      /// here than on a device).
      double thinRail(WidgetTester tester) => [
            80.0,
            for (final l in railLabels(tester))
              tester.getSize(inRail(find.text(l))).width + 16,
          ].reduce((a, b) => a > b ? a : b);

      /// The icon of [tab] as the rail draws it now.
      Rect iconOf(WidgetTester tester, HomeTab tab, {required bool selected}) {
        final d = homeDestinationOf(tab);
        return tester.getRect(inRail(find.byIcon(selected ? d.active : d.icon)));
      }

      testWidgets(
          'upright (776x1242): the rail is 80 wide, labels under the icons, '
          'the mark at the top and the profile at the bottom', (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, size: upright, shelves: false);
        expect(tester.takeException(), isNull);
        final railRect = tester.getRect(find.byType(NavigationRail));
        expect(railRect.width, thinRail(tester));
        expect(railRect.width, lessThan(220));
        expect(railRect.height, upright.height);
        expect(rail(tester).extended, isFalse);
        expect(rail(tester).labelType, NavigationRailLabelType.all);
        for (final tab in HomeTab.values) {
          final label =
              tester.getRect(inRail(find.text(homeDestinationOf(tab).label)));
          final icon = iconOf(tester, tab, selected: tab == HomeTab.home);
          expect(label.top, greaterThanOrEqualTo(icon.bottom),
              reason: '$tab label under its icon');
          expect(label.center.dx, closeTo(icon.center.dx, 0.5), reason: '$tab');
        }
        // The mark alone heads the rail: the name is not written out.
        final mark = tester.getRect(inRail(find.byType(KiroMark)));
        expect(mark.bottom,
            lessThan(iconOf(tester, HomeTab.home, selected: true).top));
        expect(inRail(find.text('Mugen Pro')), findsNothing);

        // The profile: the avatar, a button that says where it goes, under
        // the last destination and at the foot of the rail, clear of the
        // system inset (24 here).
        expect(profile(), findsOneWidget);
        expect(inRail(find.byType(ProfileAvatar)), findsOneWidget);
        final p = tester.getRect(profile());
        expect(p.top,
            greaterThan(tester.getRect(inRail(find.text('My List'))).bottom));
        expect(p.center.dx, closeTo(railRect.center.dx, 0.5));
        expect(p.bottom, lessThanOrEqualTo(upright.height - 24));
        expect(p.bottom, greaterThan(upright.height - 24 - 40));
        expect(p.width, greaterThanOrEqualTo(48));
        expect(p.height, greaterThanOrEqualTo(48));
        expect(
            tester.getSemantics(profile()),
            matchesSemantics(
                label: 'Settings', isButton: true, hasTapAction: true));
        semantics.dispose();
      });

      testWidgets(
          'sideways (1164x776): the rail is extended, at least 220 wide, '
          'labels beside the icons and "Mugen Pro" beside the mark', (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, size: sideways, shelves: false);
        expect(tester.takeException(), isNull);
        final railRect = tester.getRect(find.byType(NavigationRail));
        expect(railRect.width, greaterThanOrEqualTo(220));
        expect(railRect.width, lessThan(sideways.width / 3));
        expect(rail(tester).extended, isTrue);

        final firstIcon = iconOf(tester, HomeTab.home, selected: true);
        final firstLabel = tester.getRect(inRail(find.text('Home')));
        for (final tab in HomeTab.values) {
          final label =
              tester.getRect(inRail(find.text(homeDestinationOf(tab).label)));
          final icon = iconOf(tester, tab, selected: tab == HomeTab.home);
          expect(label.left, greaterThan(icon.right),
              reason: '$tab label beside its icon');
          expect(label.center.dy, closeTo(icon.center.dy, 1), reason: '$tab');
          // One column of icons and one of labels.
          expect(icon.center.dx, closeTo(firstIcon.center.dx, 0.5),
              reason: '$tab');
          expect(label.left, closeTo(firstLabel.left, 0.5), reason: '$tab');
          expect(label.right, lessThanOrEqualTo(railRect.right),
              reason: '$tab');
        }

        // The mark over the icons, the name beside it and read once.
        final mark = tester.getRect(inRail(find.byType(KiroMark)));
        final name = tester.getRect(inRail(find.text('Mugen Pro')));
        expect(mark.center.dx, closeTo(firstIcon.center.dx, 0.5));
        expect(mark.bottom, lessThan(firstIcon.top));
        expect(name.left, greaterThan(mark.right));
        expect(name.center.dy, closeTo(mark.center.dy, 1.5));
        expect(name.right, lessThanOrEqualTo(railRect.right));
        expect(inRail(find.bySemanticsLabel('Mugen Pro')), findsOneWidget);

        // The profile at the foot: the avatar under the icons, "Settings"
        // written beside it, one button.
        expect(profile(), findsOneWidget);
        final avatar = tester.getRect(inRail(find.byType(ProfileAvatar)));
        final word = tester.getRect(inRail(find.text('Settings')));
        expect(avatar.center.dx, closeTo(firstIcon.center.dx, 0.5));
        expect(word.left, closeTo(firstLabel.left, 0.5));
        expect(word.center.dy, closeTo(avatar.center.dy, 1));
        final p = tester.getRect(profile());
        expect(p.top,
            greaterThan(tester.getRect(inRail(find.text('My List'))).bottom));
        expect(p.bottom, lessThanOrEqualTo(sideways.height - 24));
        expect(p.bottom, greaterThan(sideways.height - 24 - 40));
        expect(p.height, greaterThanOrEqualTo(48));
        semantics.dispose();
      });

      for (final size in const [upright, sideways]) {
        testWidgets(
            '${size.width.toInt()}x${size.height.toInt()}: the profile at '
            'the foot of the rail opens Settings as a page', (tester) async {
          final semantics = tester.ensureSemantics();
          final c = await pumpShell(tester, size: size, shelves: false);
          // Settings is kept in the stack, behind the tab on screen.
          expect(find.byType(SettingsView), findsNothing);
          expect(any(SettingsView), findsOneWidget);

          await tester.tap(profile());
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(tester.takeException(), isNull);
          // A pushed page over the shell, not the shell's hidden Settings
          // page: the shell stays on its tab underneath.
          expect(Get.currentRoute, '/SettingsView');
          expect(find.byType(SettingsView), findsOneWidget);
          expect(find.byType(NavigationRail), findsNothing);
          expect(any(SettingsView), findsNWidgets(2));
          expect(c.currentIndex.value, c.indexOf(HomeTab.home));
          semantics.dispose();
        });
      }

      testWidgets(
          'turning the tablet keeps the selected tab and every page as it was',
          (tester) async {
        final c = await pumpShell(tester, size: upright);
        content.postPages = {
          1: [postFixture(1), postFixture(2)]
        };
        final home = Get.find<HiAnimeHomeController>();
        home.scrollController.jumpTo(140);
        await tester.pump();
        await tester.tap(inRail(find.text('News')));
        await go(tester, () {});
        expect(content.postCalls, [1]);
        expect(rail(tester).selectedIndex, 2);
        final stack = tester.state(any(LazyIndexedStack));
        final homeElement = tester.element(any(HiAnimeHomeView));
        final newsElement = tester.element(any(NewsView));
        final myListElement = tester.element(any(SmallAnimeListGridView));

        Future<void> turn(Size size) async {
          tester.view.physicalSize = size;
          await go(tester, () {});
          expect(tester.takeException(), isNull, reason: '$size');
          // The same tab, the same pages, nothing loaded again and Home
          // where it was scrolled to.
          expect(c.currentIndex.value, 2, reason: '$size');
          expect(rail(tester).selectedIndex, 2, reason: '$size');
          expect(identical(tester.state(any(LazyIndexedStack)), stack), isTrue,
              reason: '$size');
          expect(identical(tester.element(any(HiAnimeHomeView)), homeElement),
              isTrue,
              reason: '$size');
          expect(identical(tester.element(any(NewsView)), newsElement), isTrue,
              reason: '$size');
          expect(
              identical(
                  tester.element(any(SmallAnimeListGridView)), myListElement),
              isTrue,
              reason: '$size');
          expect(find.text('Post 1'), findsOneWidget, reason: '$size');
          expect(content.postCalls, [1], reason: '$size');
          expect(home.scrollController.offset, 140, reason: '$size');
        }

        await turn(sideways);
        expect(rail(tester).extended, isTrue);
        expect(tester.getSize(find.byType(NavigationRail)).width,
            greaterThanOrEqualTo(220));
        await turn(upright);
        expect(rail(tester).extended, isFalse);
        expect(tester.getSize(find.byType(NavigationRail)).width,
            thinRail(tester));
        // And the rail still works after the turn.
        await tester.tap(inRail(find.text('Home')));
        await go(tester, () {});
        expect(c.currentIndex.value, 0);
        expect(home.scrollController.offset, 140);
      });

      testWidgets(
          'a short window (the keyboard up on a tablet held sideways): the '
          'rail scrolls down to the profile instead of overflowing',
          (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, size: sideways, shelves: false);
        final markTop = tester.getRect(inRail(find.byType(KiroMark))).top;
        // The keyboard takes all but 300 of the window's height.
        tester.view.viewInsets = const FakeViewPadding(bottom: 476);
        addTearDown(tester.view.resetViewInsets);
        await go(tester, () {});
        expect(tester.takeException(), isNull);

        final railRect = tester.getRect(find.byType(NavigationRail));
        expect(rail(tester).extended, isTrue);
        // Taller than what the keyboard leaves: its foot is under it.
        expect(railRect.height, greaterThan(300));
        expect(tester.getRect(profile()).bottom, greaterThan(300));
        // The head of the rail is where it was: it is the foot that waits.
        expect(tester.getRect(inRail(find.byType(KiroMark))).top, markTop);

        await tester.drag(
            find.byType(NavigationRail), Offset(0, -railRect.height));
        await go(tester, () {});
        expect(tester.takeException(), isNull);
        expect(tester.getRect(profile()).bottom, lessThanOrEqualTo(300));
        semantics.dispose();
      });

      testWidgets(
          'a tablet window dragged under 600 wide (split screen) swaps the '
          'rail for the bottom bar around the same pages', (tester) async {
        final c = await pumpShell(tester, size: upright);
        content.postPages = {
          1: [postFixture(1), postFixture(2)]
        };
        final home = Get.find<HiAnimeHomeController>();
        home.scrollController.jumpTo(140);
        await tester.pump();
        await tester.tap(inRail(find.text('News')));
        await go(tester, () {});
        final stack = tester.state(any(LazyIndexedStack));
        final homeElement = tester.element(any(HiAnimeHomeView));
        final newsElement = tester.element(any(NewsView));

        Future<void> resize(Size size, {required bool railExpected}) async {
          tester.view.physicalSize = size;
          await go(tester, () {});
          expect(tester.takeException(), isNull, reason: '$size');
          expect(find.byType(NavigationRail),
              railExpected ? findsOneWidget : findsNothing,
              reason: '$size');
          expect(find.byType(AppBottomNav),
              railExpected ? findsNothing : findsOneWidget,
              reason: '$size');
          expect(c.currentIndex.value, 2, reason: '$size');
          expect(identical(tester.state(any(LazyIndexedStack)), stack), isTrue,
              reason: '$size: the pages were not built again');
          expect(identical(tester.element(any(HiAnimeHomeView)), homeElement),
              isTrue,
              reason: '$size');
          expect(identical(tester.element(any(NewsView)), newsElement), isTrue,
              reason: '$size');
          expect(find.text('Post 1'), findsOneWidget, reason: '$size');
          expect(content.postCalls, [1], reason: '$size');
          expect(home.scrollController.offset, 140, reason: '$size');
        }

        await resize(const Size(560, 1242), railExpected: false);
        await resize(upright, railExpected: true);
      });

      for (final size in const [upright, sideways]) {
        testWidgets(
            '${size.width.toInt()}x${size.height.toInt()}: one logo, in the '
            'rail; Home is laid out in the pane beside it, at the 24 gutter',
            (tester) async {
          await pumpShell(tester, size: size);
          expect(tester.takeException(), isNull);
          // The header keeps its search button and drops its own logo.
          final header = find.byType(KiroHomeHeader);
          expect(header, findsOneWidget);
          expect(find.descendant(of: header, matching: find.byType(KiroLogo)),
              findsNothing);
          expect(find.descendant(of: header, matching: find.text('Mugen Pro')),
              findsNothing);
          expect(
              find.descendant(
                  of: header,
                  matching: find.byTooltip('Search anime and manga')),
              findsOneWidget);
          expect(find.byType(KiroMark), findsOneWidget);

          // The pane is the window less the rail: the featured card and
          // the shelves start 24 in from the rail, not from the window, and
          // the card ends 24 short of the window's edge.
          final pane = tester.getRect(find.byType(NavigationRail)).right;
          final card = tester.getRect(find.byType(KiroFeaturedCard));
          expect(card.left, pane + 24);
          expect(card.right, size.width - 24);
          expect(tester.getRect(find.byType(KiroChip).first).left, pane + 24);
          // The old shelves are below the designed sections now: scroll down
          // to the first of them.
          await tester.scrollUntilVisible(find.text('Recently Updated'), 300,
              scrollable: find
                  .descendant(
                      of: find.byType(CustomScrollView),
                      matching: find.byType(Scrollable))
                  .first);
          expect(tester.getRect(find.text('Recently Updated')).left, pane + 24);
        });
      }

      for (final scale in [1.3, 2.0]) {
        for (final size in const [upright, sideways]) {
          testWidgets(
              '${size.width.toInt()}x${size.height.toInt()} at text scale '
              '$scale: every rail label is whole, inside the rail and in line',
              (tester) async {
            // No shelves on Home, as in the phone cases at 1.3x.
            await pumpShell(tester,
                size: size, textScale: scale, shelves: false);
            expect(tester.takeException(), isNull);
            final railRect = tester.getRect(find.byType(NavigationRail));
            expect(railRect.height, size.height);
            expect(railRect.right, lessThan(size.width / 2));
            final expanded = size == sideways;
            final firstIcon = iconOf(tester, HomeTab.home, selected: true);
            final words = [
              ...railLabels(tester),
              if (expanded) ...['Mugen Pro', 'Settings'],
            ];
            for (final l in words) {
              final label = inRail(find.text(l));
              final r = tester.getRect(label);
              expect(r.left, greaterThanOrEqualTo(railRect.left), reason: l);
              expect(r.right, lessThanOrEqualTo(railRect.right), reason: l);
              expect(r.bottom, lessThanOrEqualTo(size.height), reason: l);
              // Not cut short and not wrapped.
              final paragraph = tester.renderObject<RenderParagraph>(label);
              expect(paragraph.didExceedMaxLines, isFalse, reason: l);
              expect(
                  paragraph.size.width,
                  greaterThanOrEqualTo(paragraph
                          .getMaxIntrinsicWidth(double.infinity)
                          .floorToDouble()),
                  reason: '$l is as wide as its text');
            }
            for (final tab in HomeTab.values) {
              expect(
                  iconOf(tester, tab, selected: tab == HomeTab.home).center.dx,
                  closeTo(firstIcon.center.dx, 0.5),
                  reason: '$tab');
            }
            // The profile is still on screen at the foot of the rail.
            final avatar = tester.getRect(inRail(find.byType(ProfileAvatar)));
            expect(avatar.center.dx, closeTo(firstIcon.center.dx, 0.5));
            expect(avatar.bottom, lessThanOrEqualTo(size.height - 24));
          });
        }
      }
    });

    testWidgets(
        'a phone turned sideways (832x384) is still a phone: the bottom bar, '
        'no rail, and the header keeps its mark and name', (tester) async {
      await pumpShell(tester, size: const Size(832, 384), shelves: false);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(AppBottomNav), findsOneWidget);
      expect(barItems(), findsNWidgets(5));
      final header = find.byType(KiroHomeHeader);
      expect(find.descendant(of: header, matching: find.byType(KiroLogo)),
          findsOneWidget);
      expect(find.descendant(of: header, matching: find.text('Mugen Pro')),
          findsOneWidget);
    });
  });
}
