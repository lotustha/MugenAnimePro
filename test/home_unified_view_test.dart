import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/home_screen/views/app_bottom_nav.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/hi_anime_home_view.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_party_shelf.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/views/views/community_comments_shelf.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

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
  bool isAnimeInMyList(SmallAnimeDetail anime) =>
      myAnimeList.any((a) => a.title == anime.title);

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
  bool loadedOnce = false;
  final RxList<WatchParty> live = <WatchParty>[].obs;

  @override
  bool get enabled => true;
  @override
  List<WatchParty> get stripParties => live.toList();
  @override
  Future<void> refreshParties() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One title people are talking about, so the comments shelf is shown.
class _FakeComments extends GetxService implements CommentService {
  @override
  Future<List<CommentFeedItem>> recent({int limit = 12}) async => const [
        CommentFeedItem(
          title: 'Talked About',
          imageUrl: _commentArt,
          detailUrl: '/series/talked-about/',
          total: 1,
          comments: [
            FeedComment(
              displayName: 'Asha',
              body: 'So good',
              targetType: 'anime',
              targetId: '/series/talked-about/',
            ),
          ],
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _commentArt = 'https://img.example/talked-about.jpg';

/// A picture that is "still loading" for the whole test, standing in the
/// image cache where the comment card's thumbnail goes, so nothing reaches
/// the network or the disk cache.
void _holdCommentArt() {
  late Object key;
  ResizeImage.resizeIfNeeded(
          120, null, const CachedNetworkImageProvider(_commentArt))
      .obtainKey(ImageConfiguration.empty)
      .then((k) => key = k);
  imageCache.putIfAbsent(key, () => _HeldArt());
  addTearDown(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });
}

class _HeldArt extends ImageStreamCompleter {}

/// An episode on its way down, so Home shows its Downloads section.
DownloadItem _download() => DownloadItem(
      key: 'saved-show-1x1',
      animeTitle: 'Saved Show',
      animeDetailUrl: '/series/saved-show/',
      posterUrl: '',
      episodeTitle: 'Episode 1',
      episodeLink: '/episode/saved-show-1x1/',
      season: 1,
      episodeNumber: 1,
      resolution: '720p',
      audioName: 'Hindi',
      audioLang: 'hi',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: DownloadStatus.downloading,
      createdAt: DateTime(2026, 12, 6),
    );

const _liveParty = WatchParty(
  id: 1,
  hostUid: 'h',
  title: 'Room',
  animeTitle: 'Naruto',
  detailUrl: '/series/naruto/',
  episodePath: '/ep/1',
  posterUrl: '',
  memberCount: 3,
);

class _FakeSource implements CatalogueSource {
  _FakeSource(this.id, this.feed);

  @override
  final CatalogueId id;
  final HomeFeed feed;
  bool down = false;

  @override
  Future<HomeFeed> home() async => down ? throw 'down' : feed;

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

void main() {
  var n = 0;
  late HomeFilter filter;
  late _FakeParties parties;
  late (_FakeSource, _FakeSource) sources;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_home_view').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  tearDown(() {
    openAnimeDetailOverride = null;
    openWatchDirectOverride = null;
  });

  /// [extras] adds the shelves that need something to show: a live party,
  /// a title people are talking about and a download.
  Future<void> pumpHome(WidgetTester tester,
      {bool down = false,
      bool shell = false,
      Size size = const Size(420, 9000),
      bool extras = false}) async {
    // Tall enough that every shelf is built without scrolling.
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Real file IO: it never completes inside the test's fake-async zone.
    final name = 'home_view_${n++}';
    late final GetStorage box;
    await tester.runAsync(() async {
      await GetStorage.init(name);
      box = GetStorage(name);
      await box.erase();
    });
    Get.reset();
    filter = Get.put(HomeFilter(box: box));
    Get.put<LocalStorageService>(_FakeStorage());
    Get.put<GlobalSettingsProvider>(_FakeSettings());
    Get.put<RecommendationService>(_FakeRecs());
    final downloads = _FakeDownloads();
    Get.put<DownloadService>(downloads);
    parties = _FakeParties();
    Get.put<WatchPartyListController>(parties);
    if (extras) {
      _holdCommentArt();
      Get.put<CommentService>(_FakeComments());
      downloads.items.add(_download());
      parties.live.add(_liveParty);
    }

    final sub = _FakeSource(CatalogueId.anikoto, [
      _row('spot', CatalogueId.anikoto, 3),
      [
        _c('Naruto', CatalogueId.anikoto),
        ..._row('srec', CatalogueId.anikoto, 2)
      ],
      _row('sadd', CatalogueId.anikoto, 3),
      [],
    ]);
    final hin = _FakeSource(CatalogueId.hindi, [
      _row('trend', CatalogueId.hindi, 3),
      [_c('Naruto', CatalogueId.hindi), ..._row('hrec', CatalogueId.hindi, 2)],
      _row('cart', CatalogueId.hindi, 3),
      _row('mov', CatalogueId.hindi, 3),
    ]);
    sub.down = down;
    hin.down = down;
    sources = (sub, hin);
    final controller = HiAnimeHomeController(
      bestFetcher: (w) async => _row('best$w', CatalogueId.hindi, 3),
      sourceOf: (id) => id == CatalogueId.anikoto ? sub : hin,
      filter: filter,
      box: box,
    );
    Get.put(controller);
    await tester.runAsync(controller.refreshHome);

    if (shell) {
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
    }
    await tester.pumpWidget(GetMaterialApp(
      home: shell
          ? Scaffold(
              extendBody: true,
              bottomNavigationBar:
                  AppBottomNav(currentIndex: HomeTab.home.index, onTap: (_) {}),
              body: HiAnimeHomeView(),
            )
          : HiAnimeHomeView(),
    ));
    await tester.pump();
  }

  Future<void> choose(WidgetTester tester, String pill) async {
    await tester.tap(find.text(pill).first);
    await tester.pump();
  }

  testWidgets('All shows every shelf in the spec order, with badges',
      (tester) async {
    await pumpHome(tester);

    expect(find.text('All'), findsOneWidget);
    expect(find.text('Hindi'), findsWidgets);
    expect(find.text('Categories'), findsOneWidget);
    // The redesign: the featured card where the billboard was.
    expect(find.byType(HomeBillboard), findsNothing);
    expect(find.byType(KiroFeaturedCard), findsOneWidget);
    // Empty here, so zero-height: offstage to the default finder.
    expect(
        find.byType(KiroContinueWatching, skipOffstage: false), findsOneWidget);

    final order = [
      'Featured premiere',
      'Trending now',
      'Top 10 this week',
      'Recently Updated',
      'Watch parties',
      'Best this month',
      'Recently Added',
      'Cartoon on Mugen Pro',
      'Latest Anime Movies',
    ];
    final ys = [
      for (final t in order) tester.getTopLeft(find.text(t).first).dy,
    ];
    for (var i = 1; i < ys.length; i++) {
      expect(ys[i], greaterThan(ys[i - 1]), reason: '${order[i]} order');
    }
    expect(find.byType(LanguageBadge), findsWidgets);
    // The old floating card and the old history row are gone.
    expect(find.text('Watched History'), findsNothing);
  });

  testWidgets('Hindi hides Recently Added and badges, keeps Hindi shelves',
      (tester) async {
    await pumpHome(tester);
    await choose(tester, 'Hindi');
    expect(find.text('Categories'), findsOneWidget);

    expect(find.text('Recently Added'), findsNothing);
    expect(find.text('Cartoon on Mugen Pro'), findsOneWidget);
    expect(find.text('Latest Anime Movies'), findsOneWidget);
    expect(find.text('Top 10 this week'), findsOneWidget);
    expect(find.text('Best this month'), findsOneWidget);
    expect(find.byType(LanguageBadge), findsNothing);
  });

  testWidgets('Sub/Dub hides the Hindi-keyed and Hindi-only shelves',
      (tester) async {
    await pumpHome(tester);
    expect(find.text('Categories'), findsOneWidget);
    await choose(tester, 'Sub/Dub');

    expect(find.text('Top 10 this week'), findsNothing);
    expect(find.text('Best this month'), findsNothing);
    expect(find.text('Cartoon on Mugen Pro'), findsNothing);
    expect(find.text('Latest Anime Movies'), findsNothing);
    expect(find.text('Categories'), findsNothing);
    expect(find.text('Recently Updated'), findsOneWidget);
    expect(find.text('Recently Added'), findsOneWidget);
    expect(find.byType(LanguageBadge), findsNothing);
  });

  testWidgets('dual card opens Watch in and plays the chosen catalogue',
      (tester) async {
    final opened = <SmallAnimeDetail>[];
    openWatchDirectOverride = opened.add;
    await pumpHome(tester);

    await tester.tap(find.text('Naruto').first);
    await tester.pumpAndSettle();
    expect(find.text('Watch in'), findsOneWidget);
    expect(find.text('Play in Sub/Dub'), findsOneWidget);
    await tester.tap(find.text('Play in Hindi'));
    await tester.pumpAndSettle();
    expect(opened.single.source, CatalogueId.hindi.key);
  });

  testWidgets('bottom spacer clears the nav bar, inset and 16', (tester) async {
    await pumpHome(tester);
    final spacer =
        tester.widget<SizedBox>(find.byKey(HiAnimeHomeView.bottomSpacerKey));
    expect(spacer.height, kBottomNavHeight + 0 + 16);
  });

  testWidgets('inside the real shell the spacer clears the bar exactly once',
      (tester) async {
    await pumpHome(tester, shell: true);
    final spacer =
        tester.widget<SizedBox>(find.byKey(HiAnimeHomeView.bottomSpacerKey));
    expect(spacer.height, kBottomNavHeight + 24 + 16);
  });

  testWidgets('the featured card shows the first spotlight title',
      (tester) async {
    await pumpHome(tester);
    // All interleaves the catalogues, Sub/Dub first.
    expect(
        find.descendant(
            of: find.byType(KiroFeaturedCard), matching: find.text('spot0')),
        findsOneWidget);
  });

  testWidgets(
      'party shelf: nothing while first loading, heading and card after',
      (tester) async {
    await pumpHome(tester);
    parties.loading.value = true;
    await tester.pump();
    expect(find.text('Watch parties'), findsNothing);
    expect(find.text('Join with a code'), findsNothing);
    expect(find.byType(HomePartyShelf, skipOffstage: false), findsOneWidget);

    parties
      ..loadedOnce = true
      ..loading.value = false;
    await tester.pump();
    // No other entry to Join-by-code / the party list exists: keep them,
    // under a heading that says what the section is.
    expect(find.text('Watch parties'), findsOneWidget);
    expect(find.text('Watch an episode live with friends'), findsOneWidget);
    expect(find.text('Join with a code'), findsOneWidget);
    expect(find.text('Browse parties'), findsOneWidget);
    expect(find.text('View all'), findsNothing);

    // A refresh with nothing live (pull-to-refresh, the first-load retry)
    // keeps the heading and card: the rows below must not jump up.
    parties.loading.value = true;
    await tester.pump();
    expect(find.text('Watch parties'), findsOneWidget);
    expect(find.text('Browse parties'), findsOneWidget);

    parties.live.add(const WatchParty(
      id: 1,
      hostUid: 'h',
      title: 'Room',
      animeTitle: 'Naruto',
      detailUrl: '/series/naruto/',
      episodePath: '/ep/1',
      posterUrl: '',
      memberCount: 3,
    ));
    parties.loading.value = true; // a background refresh keeps the strip
    await tester.pump();
    expect(find.text('Watch parties'), findsOneWidget);
    expect(find.text('Browse parties'), findsNothing);
    // The join circle sits after the live parties.
    expect(tester.getTopLeft(find.text('Join with a code')).dx,
        greaterThan(tester.getTopLeft(find.text('Room')).dx));

    // The accent is the LIVE ring only: the member count and the Join circle
    // are off-white, never a blue fill.
    final count = find.descendant(
        of: find.byType(HomePartyShelf), matching: find.text('3'));
    expect(tester.widget<Text>(count).style!.color, AppColors.onAction);
    final badge = tester.widget<Container>(
        find.ancestor(of: count, matching: find.byType(Container)).first);
    expect((badge.decoration! as BoxDecoration).color, AppColors.action);
    expect(tester.widget<Icon>(find.byIcon(Icons.key_rounded)).color,
        AppColors.text);
  });

  testWidgets('both catalogues down with nothing cached: message and Retry',
      (tester) async {
    await pumpHome(tester, down: true);
    expect(find.text("Couldn't load anime"), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.byType(KiroFeaturedCard), findsNothing);
    // The redesign's primary button.
    expect(find.widgetWithText(KiroButton, 'Retry'), findsOneWidget);

    sources.$1.down = false;
    sources.$2.down = false;
    await tester.runAsync(() async {
      await tester.tap(find.text('Retry'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(find.text("Couldn't load anime"), findsNothing);
    expect(find.byType(KiroFeaturedCard), findsOneWidget);
  });

  // Every shelf starts at the page gutter: 16 on a phone, as it always
  // was, and 24 on a tablet (776 wide upright, 1164 sideways).
  for (final (size, gutter) in const [
    (Size(420, 9000), 16.0),
    (Size(776, 9000), 24.0),
    (Size(1164, 9000), 24.0),
  ]) {
    testWidgets(
        '${size.width.toInt()} wide: the chips, the featured card and every '
        'shelf start ${gutter.toInt()} in', (tester) async {
      await pumpHome(tester, size: size, extras: true);
      // The comments arrive a frame after the shelf is built.
      await tester.pump();
      expect(tester.takeException(), isNull);

      expect(tester.getRect(find.byType(KiroChip).first).left, gutter);
      final card = tester.getRect(find.byType(KiroFeaturedCard));
      expect(card.left, gutter);
      expect(card.right, size.width - gutter);

      for (final title in [
        'Top 10 this week',
        'Recently Updated',
        'Watch parties',
        'People are talking',
        'Downloads',
        'Best this month',
        'Recently Added',
        'Cartoon on Mugen Pro',
        'Latest Anime Movies',
      ]) {
        expect(tester.getRect(find.text(title)).left, gutter, reason: title);
      }
      // What each shelf holds starts there too.
      expect(
          tester
              .getRect(find
                  .descendant(
                      of: find.widgetWithText(HomeRow, 'Recently Updated'),
                      matching: find.byType(HomePosterCard))
                  .first)
              .left,
          gutter);
      expect(
          tester
              .getRect(find
                  .descendant(
                      of: find.byType(CommunityCommentsShelf),
                      matching: find.byType(InkWell))
                  .first)
              .left,
          gutter);
      expect(tester.getRect(find.text('Saved Show')).left, gutter);
      // A party is a 66 px circle in a 78 px tile: on a tablet the circle
      // itself is at the gutter; on a phone the tile starts 12 in, as it did.
      final tile = tester.getRect(find.descendant(
          of: find.byType(HomePartyShelf),
          matching: find.byKey(const ValueKey(1))));
      expect(tile.left, gutter == 24 ? 24 - 6 : 12);
    });
  }

  // A phone is turned sideways only on the watch page, but its shelves are
  // pinned there all the same: none of them takes the tablet gutter.
  for (final (size, wide, comments) in const [
    (Size(832, 384), 20.0, 20.0),
    (Size(915, 412), 20.0, 28.0),
  ]) {
    testWidgets(
        'a phone turned sideways (${size.width.toInt()}x'
        '${size.height.toInt()}) keeps its own shelf gutters', (tester) async {
      await pumpHome(tester, size: size, extras: true);
      await tester.pump();
      final c = Get.find<HiAnimeHomeController>();
      double leftOf(String title) =>
          tester.getRect(find.text(title, skipOffstage: false)).left;
      Future<void> show(String title) async {
        await tester.scrollUntilVisible(find.text(title), 200,
            scrollable: find
                .descendant(
                    of: find.byType(CustomScrollView),
                    matching: find.byType(Scrollable))
                .first);
      }

      // The chips start at the shelves' gutter, as the mock lays them out.
      expect(tester.getRect(find.byType(KiroChip).first).left, wide);
      await show('Recently Updated');
      expect(leftOf('Recently Updated'), wide);
      await show('Watch parties');
      expect(leftOf('Watch parties'), wide);
      expect(
          tester
              .getRect(find.descendant(
                  of: find.byType(HomePartyShelf),
                  matching: find.byKey(const ValueKey(1))))
              .left,
          12);
      await show('People are talking');
      expect(leftOf('People are talking'), comments);
      await show('Downloads');
      expect(leftOf('Downloads'), 16);
      expect(tester.getRect(find.text('Saved Show')).left, 16);
      expect(c.scrollController.offset, greaterThan(0));
    });
  }

  testWidgets('Recently Added has a See all', (tester) async {
    await pumpHome(tester);
    final row = find.ancestor(
        of: find.text('Recently Added'), matching: find.byType(HomeRow));
    expect(find.descendant(of: row, matching: find.text('See all')),
        findsOneWidget);
  });
}
