import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/hindi_anime_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/title_facts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/hi_anime_home_view.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/view-more/views/view_more_view.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

// Every "See all" on Mugen Pro's home opened a listing that said "No anime found"
// (owner's phone, release build, 2026-12-15) although the server answered
// each one with a full page. These tests open each home See all the way a
// person does and require the listing to show the catalogue's cards. The
// Hindi catalogue runs through the real HindiAnimeSource (where the bug was)
// and Sub/Dub through the real AnikotoSource over a stubbed HTTP adapter.

// ---- Stand-ins for services whose real constructors reach Firebase/network.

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
  List<Episode> getThisAnimeWatchedEpisodeList(SmallAnimeDetail a) =>
      const [];
  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) => false;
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
  bool get enabled => true;
  @override
  List<WatchParty> get stripParties => const [];
  @override
  Future<void> refreshParties() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Home's own rows: what is on Home before any See all is tapped.
class _HomeSource implements CatalogueSource {
  _HomeSource(this.id, this.feed);
  @override
  final CatalogueId id;
  final HomeFeed feed;
  @override
  Future<HomeFeed> home() async => feed;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Hindi API client below HindiAnimeSource: one listing page per api,
/// typed exactly as the real one is.
class _HindiApi implements ApiServiceProvider {
  final asked = <String>[];
  bool down = false;

  @override
  Future<List<SmallAnimeDetail>> getViewMoreAnimeList(
      {required String api, required int page}) async {
    asked.add('$api#$page');
    if (down) throw const SocketException('down');
    if (page > 1) return <SmallAnimeDetail>[];
    return [
      for (var i = 0; i < 4; i++)
        SmallAnimeDetail(
          title: 'Hindi ${_slug(api)} $i',
          imageUrl: '',
          detailUrl: '/series/h$i/',
          subCount: 0,
        ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _slug(String api) => api.replaceAll(RegExp(r'[^a-z]+'), '');

/// anikoto's HTTP answers: one page of `results` per listing path.
class _AnikotoHttp implements HttpClientAdapter {
  final asked = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path.split('/anikoto').last;
    final page = options.uri.queryParameters['page'];
    asked.add('$path#$page');
    final results = page == '1'
        ? [
            for (var i = 0; i < 4; i++)
              {
                'id': 'a-${_slug(path)}-$i',
                'title': 'SubDub ${_slug(path)} $i',
                'image': '',
                'type': 'TV',
                'sub': 3,
              }
          ]
        : const [];
    return ResponseBody.fromString(jsonEncode({'results': results}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });
  }

  @override
  void close({bool force = false}) {}
}

class _TestCatalogue extends Catalogue {
  _TestCatalogue(this.hindi, this.anikoto);
  final CatalogueSource hindi;
  final CatalogueSource anikoto;

  @override
  // The real one builds its sources from the server config.
  // ignore: must_call_super
  void onInit() {}

  @override
  CatalogueSource sourceById(CatalogueId id) =>
      id == CatalogueId.anikoto ? anikoto : hindi;
}

SmallAnimeDetail _c(String title, CatalogueId id) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: id == CatalogueId.hindi
        ? '/series/${title.toLowerCase()}/'
        : 'anikoto-${title.toLowerCase()}',
    subCount: 1,
    type: 'TV',
    source: id.key);

List<SmallAnimeDetail> _row(String prefix, CatalogueId id) =>
    [for (var i = 0; i < 3; i++) _c('$prefix$i', id)];

void main() {
  var n = 0;
  late _HindiApi hindiApi;
  late _AnikotoHttp anikotoHttp;
  late HomeFilter filter;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_see_all').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  tearDown(() {
    featuredMayAdvanceOverride = null;
    Get.reset();
  });

  Future<void> pumpHome(WidgetTester tester, {LanguageFilter? only}) async {
    tester.view.physicalSize = const Size(390, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    featuredMayAdvanceOverride = () => false;

    final name = 'see_all_${n++}';
    late final GetStorage box;
    await tester.runAsync(() async {
      await GetStorage.init(name);
      box = GetStorage(name);
      await box.erase();
    });
    Get.reset();
    filter = Get.put(HomeFilter(box: box));
    if (only != null) filter.filter.value = only;
    Get.put<LocalStorageService>(_FakeStorage());
    Get.put<GlobalSettingsProvider>(_FakeSettings());
    Get.put<RecommendationService>(_FakeRecs());
    Get.put<DownloadService>(_FakeDownloads());
    Get.put<WatchPartyListController>(_FakeParties());

    hindiApi = _HindiApi();
    anikotoHttp = _AnikotoHttp();
    Get.put<Catalogue>(_TestCatalogue(
      HindiAnimeSource(hindiApi),
      AnikotoSource(
        baseUrl: AnikotoSource.defaultBaseUrl,
        dio: Dio(BaseOptions(baseUrl: AnikotoSource.defaultBaseUrl))
          ..httpClientAdapter = anikotoHttp,
      ),
    ));

    final sub = _HomeSource(CatalogueId.anikoto, [
      [_c('Overgeared', CatalogueId.anikoto)],
      _row('srec', CatalogueId.anikoto),
      _row('sadd', CatalogueId.anikoto),
      [],
    ]);
    final hin = _HomeSource(CatalogueId.hindi, [
      [_c('Dandadan', CatalogueId.hindi)],
      _row('hrec', CatalogueId.hindi),
      _row('cart', CatalogueId.hindi),
      _row('mov', CatalogueId.hindi),
    ]);
    final controller = HiAnimeHomeController(
      bestFetcher: (w) async => _row('best$w', CatalogueId.hindi),
      factsFetcher: (item) async => TitleFacts(
        synopsis: '',
        genres: const [],
        type: 'TV',
        latestEpisode: 1,
        fetchedAt: DateTime.now(),
      ),
      sourceOf: (id) => id == CatalogueId.anikoto ? sub : hin,
      filter: filter,
      box: box,
    );
    Get.put(controller);
    await tester.runAsync(controller.refreshHome);
    await tester.pumpWidget(GetMaterialApp(
      home: HiAnimeHomeView(),
      // As the app routes.
      defaultTransition: Transition.cupertino,
      transitionDuration: const Duration(milliseconds: 260),
    ));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder rowSeeAll(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(HomeRow)),
      matching: find.text('See all'));

  Future<void> openSeeAll(WidgetTester tester, Finder seeAll) async {
    await tester.ensureVisible(seeAll);
    await tester.pump();
    await tester.tap(seeAll);
    await settle(tester);
    expect(find.byType(ViewMoreView), findsOneWidget);
  }

  List<String> cardTitles() => [
        for (final card
            in find.byType(PosterCard).evaluate().map((e) => e.widget))
          (card as PosterCard).title,
      ];

  final cases = <(String, Finder Function(), List<String>, List<String>)>[
    (
      'Trending now',
      () => find.byKey(const ValueKey('seeAll:Trending now')),
      ['/trending?window=week#1'],
      [],
    ),
    (
      'Recently Updated',
      () => rowSeeAll('Recently Updated'),
      ['/recently-updated#1'],
      ['/recent-episodes#1'],
    ),
    (
      'Best this month',
      () => rowSeeAll('Best this month'),
      ['/trending?window=month#1'],
      [],
    ),
    (
      'Recently Added',
      () => rowSeeAll('Recently Added'),
      [],
      ['/recent-added#1'],
    ),
    (
      'Cartoon on Mugen Pro',
      () => rowSeeAll('Cartoon on Mugen Pro'),
      ['/category/type/cartoon/#1'],
      [],
    ),
    (
      'Latest Anime Movies',
      () => rowSeeAll('Latest Anime Movies'),
      ['/category/type/anime/?type=movies#1'],
      [],
    ),
  ];

  for (final (title, seeAll, hindiAsked, anikotoAsked) in cases) {
    testWidgets('$title: See all opens a listing that shows its cards',
        (tester) async {
      await pumpHome(tester);
      await openSeeAll(tester, seeAll());

      expect(tester.takeException(), isNull);
      expect(hindiApi.asked, hindiAsked);
      expect(anikotoHttp.asked, anikotoAsked);
      expect(find.text('No anime found'), findsNothing);
      expect(find.text(title), findsWidgets); // the page title
      final cards = cardTitles();
      expect(cards, hasLength(4 * (hindiAsked.length + anikotoAsked.length)));
      if (hindiAsked.isNotEmpty) {
        expect(cards.where((t) => t.startsWith('Hindi ')), hasLength(4));
      }
      if (anikotoAsked.isNotEmpty) {
        expect(cards.where((t) => t.startsWith('SubDub ')), hasLength(4));
      }
    });
  }

  testWidgets('a listing that fails to load says so and offers Retry, '
      'which loads it', (tester) async {
    await pumpHome(tester);
    hindiApi.down = true;
    await openSeeAll(tester, rowSeeAll('Cartoon on Mugen Pro'));

    expect(find.text('No anime found'), findsNothing);
    expect(find.text("Couldn't load this list"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(PosterCard), findsNothing);

    hindiApi.down = false;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text("Couldn't load this list"), findsNothing);
    expect(cardTitles(), hasLength(4));
    expect(hindiApi.asked,
        ['/category/type/cartoon/#1', '/category/type/cartoon/#1']);
  });
}
