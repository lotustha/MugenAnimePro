import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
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
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/title_facts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/hi_anime_home_view.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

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

  /// Title -> the episodes watched, newest first.
  final Map<String, List<Episode>> watched = {};

  @override
  List<Episode> getThisAnimeWatchedEpisodeList(SmallAnimeDetail a) =>
      watched[a.title] ?? const [];

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) =>
      myAnimeList.any((a) => a.title == anime.title);

  @override
  void toggleFavorite(SmallAnimeDetail anime) => isAnimeInMyList(anime)
      ? myAnimeList.removeWhere((a) => a.title == anime.title)
      : myAnimeList.add(anime);

  @override
  List<MapEntry<int, SmallAnimeDetail>> removeFromWatchedHistory(
      Iterable<String> titles) {
    final drop = titles.toSet();
    final removed = [
      for (var i = 0; i < myWatchedHistoryList.length; i++)
        if (drop.contains(myWatchedHistoryList[i].title))
          MapEntry(i, myWatchedHistoryList[i]),
    ];
    myWatchedHistoryList.removeWhere((h) => drop.contains(h.title));
    return removed;
  }

  @override
  void restoreWatchedHistory(List<MapEntry<int, SmallAnimeDetail>> removed) {
    for (final e in removed) {
      myWatchedHistoryList.insert(
          e.key.clamp(0, myWatchedHistoryList.length), e.value);
    }
  }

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
  void clearContinueWatching() {
    globalMainAnime.value = null;
    globalShortAnimeDetail.value = null;
    globalAnimeEpisode.value = null;
  }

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

class _FakeSource implements CatalogueSource {
  _FakeSource(this.id, this.feed);

  @override
  final CatalogueId id;
  final HomeFeed feed;
  bool down = false;

  /// When set, home() waits for it: the first load is still on its way.
  Completer<void>? hold;

  @override
  Future<HomeFeed> home() async {
    await hold?.future;
    return down ? throw 'down' : feed;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _c(String title, CatalogueId id,
        {String type = 'TV', int? dub}) =>
    SmallAnimeDetail(
        title: title,
        imageUrl: '',
        detailUrl: id == CatalogueId.hindi
            ? '/series/${title.toLowerCase()}/'
            : '/anikoto/${title.toLowerCase()}',
        subCount: 1,
        dubCount: dub,
        type: type,
        source: id.key);

List<SmallAnimeDetail> _row(String prefix, CatalogueId id, int n) =>
    [for (var i = 0; i < n; i++) _c('$prefix$i', id)];

Anime _anime(String title, {String duration = '24m'}) =>
    Anime.empty().copyWithForTest(title: title, duration: duration);

extension on Anime {
  Anime copyWithForTest({required String title, required String duration}) =>
      Anime(
        title: title,
        japaneseTitle: '',
        imageUrl: '',
        watchUrl: '/w',
        ageRating: '',
        quality: '',
        subbedEpisodes: 0,
        dubbedEpisodes: 0,
        totalEpisodes: 12,
        type: 'TV',
        duration: duration,
        status: '',
        aired: '',
        premiered: '',
        malScore: 0,
        genres: const [],
        studio: '',
        producers: const [],
        synopsis: '',
        shareCount: 0,
        watch2getherUrl: '',
      );
}

TitleFacts _facts(SmallAnimeDetail item) => TitleFacts(
      synopsis: 'About ${item.title}.',
      genres: ['Genre of ${item.title}', 'Other'],
      type: 'TV',
      latestEpisode: 14,
      fetchedAt: DateTime.now(),
    );

void main() {
  var n = 0;
  late HomeFilter filter;
  late _FakeStorage storage;
  late _FakeSettings settings;
  late (_FakeSource, _FakeSource) sources;
  late HiAnimeHomeController controller;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_kiro_home').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  tearDown(() {
    openAnimeDetailOverride = null;
    openWatchDirectOverride = null;
    resumeInProgressOverride = null;
    openHistoryOverride = null;
    openSearchOverride = null;
    openCategoriesOverride = null;
    featuredMayAdvanceOverride = null;
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    bool down = false,
    bool hold = false,
    bool emptyHero = false,
    String subHero = 'Overgeared',
    TitleFacts Function(SmallAnimeDetail item)? factsOf,
    List<SmallAnimeDetail> history = const [],
    bool inProgress = false,
    Size size = const Size(390, 4000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final name = 'kiro_home_${n++}';
    late final GetStorage box;
    await tester.runAsync(() async {
      await GetStorage.init(name);
      box = GetStorage(name);
      await box.erase();
    });
    Get.reset();
    filter = Get.put(HomeFilter(box: box));
    storage = _FakeStorage()..myWatchedHistoryList.addAll(history);
    Get.put<LocalStorageService>(storage);
    settings = _FakeSettings();
    if (inProgress) {
      settings.globalMainAnime.value = _anime('Solo Leveling');
      settings.globalShortAnimeDetail.value =
          _c('Solo Leveling', CatalogueId.anikoto);
      settings.globalAnimeEpisode.value =
          Episode(title: 'Arise from the Shadow', order: 3);
      settings.globalProgressBar.value = 0.5;
    }
    Get.put<GlobalSettingsProvider>(settings);
    Get.put<RecommendationService>(_FakeRecs());
    Get.put<DownloadService>(_FakeDownloads());
    Get.put<WatchPartyListController>(_FakeParties());

    final sub = _FakeSource(CatalogueId.anikoto, [
      emptyHero ? [] : [_c(subHero, CatalogueId.anikoto)],
      _row('srec', CatalogueId.anikoto, 2),
      _row('sadd', CatalogueId.anikoto, 2),
      [],
    ]);
    final hin = _FakeSource(CatalogueId.hindi, [
      emptyHero ? [] : [_c('Dandadan', CatalogueId.hindi)],
      _row('hrec', CatalogueId.hindi, 2),
      _row('cart', CatalogueId.hindi, 2),
      _row('mov', CatalogueId.hindi, 2),
    ]);
    sub.down = down;
    hin.down = down;
    if (hold) {
      sub.hold = Completer();
      hin.hold = Completer();
    }
    sources = (sub, hin);
    controller = HiAnimeHomeController(
      bestFetcher: (w) async => [
        _c('Kaiju', CatalogueId.hindi),
        _c('Frieren', CatalogueId.hindi),
        _c('Dan', CatalogueId.hindi),
        _c('Fourth', CatalogueId.hindi),
      ],
      factsFetcher: (item) async => (factsOf ?? _facts)(item),
      sourceOf: (id) => id == CatalogueId.anikoto ? sub : hin,
      filter: filter,
      box: box,
    );
    Get.put(controller);
    if (!hold) await tester.runAsync(controller.refreshHome);

    await tester.pumpWidget(GetMaterialApp(home: HiAnimeHomeView()));
    // Let the facts fetches land.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text).first).dy;

  group('layout', () {
    testWidgets('header, chips, then the three designed sections in order, '
        'and the old shelves below', (tester) async {
      await pumpHome(tester,
          history: [_c('Wind Breaker', CatalogueId.anikoto)]);
      expect(tester.takeException(), isNull);

      expect(find.text('Mugen Pro'), findsOneWidget);
      expect(find.byType(KiroLogo), findsOneWidget);
      final order = [
        'All',
        'Continue watching',
        'Featured premiere',
        'Trending now',
        'Top 10 this week',
        'Recently Updated',
        'Recently Added',
      ];
      for (var i = 1; i < order.length; i++) {
        expect(top(tester, order[i]), greaterThan(top(tester, order[i - 1])),
            reason: order[i]);
      }
    });

    testWidgets('the header is 61 tall under the status bar, on '
        'surface-container-lowest/95', (tester) async {
      await pumpHome(tester);
      expect(tester.getSize(find.byType(KiroHomeHeader)).height, 61);
      final box = tester.widget<DecoratedBox>(find
          .descendant(
              of: find.byType(KiroHomeHeader),
              matching: find.byType(DecoratedBox))
          .first);
      expect((box.decoration as BoxDecoration).color,
          KiroTokens.surfaceContainerLowest95);
    });

    testWidgets('search opens search', (tester) async {
      var opened = 0;
      openSearchOverride = () => opened++;
      await pumpHome(tester);
      await tester.tap(find.byTooltip('Search anime and manga'));
      expect(opened, 1);
      // The face is 36 x 36 inside a 44 dp hit box.
      expect(
          tester.getSize(find
              .descendant(
                  of: find.byType(KiroIconButton),
                  matching: find.byType(SizedBox))
              .first),
          const Size(44, 44));
    });

    testWidgets('section headings: 24 apart from what is above, 12 over '
        'their content', (tester) async {
      await pumpHome(tester);
      // Chips (34 tall, 12 under the header) then the featured heading's
      // text 24 below them.
      final chip = tester.getRect(find
          .ancestor(of: find.text('All'), matching: find.byType(AnimatedContainer))
          .first);
      expect(chip.height, 34);
      expect(chip.top, 61 + 12);
      final heading = tester.getRect(find.byType(KiroSectionHeading).first);
      // The 22 px text line sits in the middle of the 44 dp heading.
      expect(heading.top + kKiroHeadingSlack - chip.bottom, 24);
      final card = tester.getRect(find.byType(KiroFeaturedCard));
      expect(card.top - (heading.bottom - kKiroHeadingSlack), 12);
    });
  });

  group('Continue watching', () {
    testWidgets('absent with no history and nothing in progress',
        (tester) async {
      await pumpHome(tester);
      expect(find.text('Continue watching'), findsNothing);
      expect(find.byType(KiroResumeCard), findsNothing);
    });

    testWidgets('in-progress card: 256 wide, 16:9 art, EP badge, time left, '
        'progress bar, tap resumes', (tester) async {
      final resumed = <String?>[];
      resumeInProgressOverride = (short, main) => resumed.add(main?.title);
      await pumpHome(tester, inProgress: true);

      final card = find.byKey(const ValueKey('resume-in-progress'));
      expect(tester.getSize(card).width, kResumeCardWidth);
      expect(find.text('EP 03'), findsOneWidget);
      expect(find.text('Arise from the Shadow · 12m left'), findsOneWidget);
      final bar = tester.getRect(find.byKey(const ValueKey('resume-progress')));
      expect(bar.height, 4);
      expect(bar.width, kResumeCardWidth - 2);
      final art = tester.getRect(find
          .descendant(of: card, matching: find.byType(Stack))
          .first);
      expect(art.width / art.height, closeTo(16 / 9, 0.01));

      await tester.tap(card);
      expect(resumed, ['Solo Leveling']);
    });

    testWidgets('history cards follow, one per title, with their last '
        'episode and no bar; See all opens the history', (tester) async {
      var history = 0;
      openHistoryOverride = () => history++;
      final played = <SmallAnimeDetail>[];
      openWatchDirectOverride = played.add;
      await pumpHome(tester, inProgress: true, history: [
        _c('Solo Leveling', CatalogueId.anikoto), // the one in progress
        _c('Wind Breaker', CatalogueId.anikoto),
        _c('Wind Breaker', CatalogueId.anikoto),
      ]);
      storage.watched['Wind Breaker'] = [Episode(title: '', order: 7)];
      // Rebuild the lazily built cards with the episode in place.
      storage.myWatchedHistoryList.refresh();
      await tester.pump();

      expect(find.byType(KiroResumeCard), findsNWidgets(2));
      expect(find.text('EP 07'), findsOneWidget);
      expect(find.text('Episode 7'), findsOneWidget);
      expect(find.byKey(const ValueKey('resume-progress')), findsOneWidget);

      await tester.tap(find.text('Wind Breaker'));
      expect(played.single.title, 'Wind Breaker');
      await tester.tap(find.byKey(const ValueKey('seeAll:Continue watching')));
      expect(history, 1);
    });

    testWidgets('long press on the card in progress takes it off the strip',
        (tester) async {
      await pumpHome(tester, inProgress: true);
      await tester.longPress(find.byKey(const ValueKey('resume-in-progress')));
      await tester.pump();
      expect(find.byKey(const ValueKey('resume-in-progress')), findsNothing);
      expect(find.text('Continue watching'), findsNothing);
      // Let the notice time out.
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    });

    testWidgets('the last title goes too: removing the card in progress also '
        'drops it from the history, so it does not come back', (tester) async {
      await pumpHome(tester,
          inProgress: true,
          history: [_c('Solo Leveling', CatalogueId.anikoto)]);
      await tester.longPress(find.byKey(const ValueKey('resume-in-progress')));
      await tester.pump();
      expect(find.byType(KiroResumeCard), findsNothing);
      expect(find.text('Continue watching'), findsNothing);
      expect(storage.myWatchedHistoryList, isEmpty);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    });

    testWidgets('long press on a history card removes it, and Undo brings it '
        'back', (tester) async {
      await pumpHome(tester,
          history: [_c('Wind Breaker', CatalogueId.anikoto)]);
      expect(find.byType(KiroResumeCard), findsOneWidget);
      await tester.longPress(find.text('Wind Breaker'));
      await tester.pump();
      expect(find.byType(KiroResumeCard), findsNothing);
      expect(storage.myWatchedHistoryList, isEmpty);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(storage.myWatchedHistoryList.single.title, 'Wind Breaker');
      expect(find.byType(KiroResumeCard), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    });
  });

  group('Featured premiere', () {
    testWidgets('the first spotlight title on the split card, with its facts',
        (tester) async {
      await pumpHome(tester);
      final card = find.byType(KiroFeaturedCard);
      expect(find.descendant(of: card, matching: find.text('Overgeared')),
          findsOneWidget);
      expect(find.text('SPOTLIGHT'), findsOneWidget);
      expect(find.text('Sub/Dub'), findsWidgets);
      expect(find.text('TV · Ep 14'), findsOneWidget);
      expect(find.text('About Overgeared.'), findsOneWidget);
      expect(tester.widget<Text>(find.text('About Overgeared.')).maxLines, 3);

      // 5/12 poster at 3:4 beside 7/12 text.
      final cardRect = tester.getRect(card);
      final inner = cardRect.width - 2 * (KiroTokens.gutterMd + 1);
      final cols = featuredColumns(inner);
      expect(cols.poster + cols.text + KiroTokens.gutterMd, closeTo(inner, 0.01));
    });

    testWidgets('Play opens the watch flow; List toggles Saved',
        (tester) async {
      final played = <SmallAnimeDetail>[];
      openWatchDirectOverride = played.add;
      await pumpHome(tester);

      await tester.tap(find.byKey(const ValueKey('featured-play')));
      expect(played.single.title, 'Overgeared');

      expect(find.text('List'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('featured-list')));
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(storage.myAnimeList.single.title, 'Overgeared');
      // Both buttons are at least 44 tall to the touch.
      expect(
          tester.getSize(find.byKey(const ValueKey('featured-list'))).height,
          greaterThanOrEqualTo(44));
    });

    testWidgets('rotates to the next title after the billboard interval',
        (tester) async {
      featuredMayAdvanceOverride = () => true;
      await pumpHome(tester);
      expect(find.text('Overgeared'), findsOneWidget);
      await tester.pump(kBillboardInterval);
      await tester.pumpAndSettle();
      expect(find.text('Dandadan'), findsOneWidget);
      expect(find.text('Overgeared'), findsNothing);
    });

    testWidgets('does not rotate while it may not (off screen, other tab)',
        (tester) async {
      featuredMayAdvanceOverride = () => false;
      await pumpHome(tester);
      await tester.pump(kBillboardInterval * 2);
      expect(find.text('Overgeared'), findsOneWidget);
    });

    testWidgets('skeleton while the first load is on its way, hidden when '
        'it brings no spotlight', (tester) async {
      await pumpHome(tester, hold: true);
      expect(find.byType(KiroFeaturedSkeleton), findsOneWidget);
      expect(find.text('Featured premiere'), findsOneWidget);
      sources.$1.hold!.complete();
      sources.$2.hold!.complete();
      await tester.runAsync(controller.refreshHome);
      await tester.pump();
      expect(find.byType(KiroFeaturedSkeleton), findsNothing);
      expect(find.byType(KiroFeaturedCard), findsOneWidget);
    });

    Finder poster() => find.byKey(const ValueKey('featured-poster'));
    Finder dot(int n, int of) => find.bySemanticsLabel('Slide $n of $of');

    testWidgets(
        'every slide has the same card and poster size, however long '
        'its title and synopsis', (tester) async {
      featuredMayAdvanceOverride = () => false;
      const long = 'The Legendary Blacksmith Who Was Reborn As The Strongest '
          'Overgeared Player In The Whole Wide World';
      await pumpHome(tester,
          subHero: long,
          factsOf: (item) => item.title == long
              ? TitleFacts(
                  synopsis: List.filled(40, 'A very long synopsis.').join(' '),
                  genres: const ['Action'],
                  type: 'TV',
                  latestEpisode: 1200,
                  fetchedAt: DateTime.now(),
                )
              : TitleFacts(
                  synopsis: 'Short.',
                  genres: const ['Action'],
                  type: 'TV',
                  latestEpisode: 1,
                  fetchedAt: DateTime.now(),
                ));
      expect(tester.takeException(), isNull);
      final handle = tester.ensureSemantics();
      final card1 = tester.getSize(find.byType(KiroFeaturedCard));
      final poster1 = tester.getSize(poster());
      // The design's 3:4 poster box, 5 of the 12 columns wide.
      expect(poster1.width / poster1.height, closeTo(3 / 4, 0.001));

      await tester.tap(dot(2, 2));
      await tester.pumpAndSettle();
      expect(find.text('Dandadan'), findsWidgets);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(KiroFeaturedCard)), card1);
      expect(tester.getSize(poster()), poster1);
      handle.dispose();
    });

    testWidgets(
        'page dots under the card: centred, the active one a primary '
        'pill, tap one to go to its slide', (tester) async {
      featuredMayAdvanceOverride = () => false;
      await pumpHome(tester);
      final handle = tester.ensureSemantics();
      expect(dot(1, 2), findsOneWidget);
      expect(dot(2, 2), findsOneWidget);

      final card = tester.getRect(find.byType(KiroFeaturedCard));
      final dots = tester.getRect(find.byKey(const ValueKey('featured-dots')));
      expect(dots.top, greaterThanOrEqualTo(card.bottom));
      expect(dots.center.dx, closeTo(card.center.dx, 0.5));

      Size pip(int i) =>
          tester.getSize(find.byKey(ValueKey('featured-dot-$i')));
      Color fill(int i) => ((tester
              .widget<AnimatedContainer>(
                  find.byKey(ValueKey('featured-dot-$i')))
              .decoration!) as BoxDecoration)
          .color!;
      expect(pip(0).width, greaterThan(pip(0).height)); // pill
      expect(pip(1).width, pip(1).height); // dot
      expect(fill(0), KiroTokens.primary);
      expect(fill(1), isNot(KiroTokens.primary));
      expect(tester.getSemantics(dot(1, 2)),
          isSemantics(isSelected: true, isButton: true));

      await tester.tap(dot(2, 2));
      await tester.pumpAndSettle();
      expect(find.text('Overgeared'), findsNothing);
      expect(find.text('Dandadan'), findsWidgets);
      expect(fill(1), KiroTokens.primary);
      expect(pip(1).width, greaterThan(pip(1).height));
      expect(pip(0).width, pip(0).height);
      handle.dispose();
    });

    testWidgets('the dots follow the auto-advance', (tester) async {
      featuredMayAdvanceOverride = () => true;
      await pumpHome(tester);
      await tester.pump(kBillboardInterval);
      await tester.pumpAndSettle();
      final active = tester.widget<AnimatedContainer>(
          find.byKey(const ValueKey('featured-dot-1')));
      expect((active.decoration! as BoxDecoration).color, KiroTokens.primary);
    });

    testWidgets('no dots for a single slide', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('Hindi').first);
      await tester.pumpAndSettle();
      expect(find.byType(KiroFeaturedCard), findsOneWidget);
      expect(find.byKey(const ValueKey('featured-dots')), findsNothing);
    });

    testWidgets('reduced motion: slides and dots change without animating',
        (tester) async {
      featuredMayAdvanceOverride = () => false;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pumpHome(tester);
      final handle = tester.ensureSemantics();
      final dot0 = tester.widget<AnimatedContainer>(
          find.byKey(const ValueKey('featured-dot-0')));
      expect(dot0.duration, Duration.zero);
      await tester.tap(dot(2, 2));
      await tester.pump();
      expect(find.text('Overgeared'), findsNothing);
      handle.dispose();
    });

    testWidgets(
        'a slide change: the art crossfades and settles from 1.03, '
        'the text fades up, the buttons hold, the height holds',
        (tester) async {
      featuredMayAdvanceOverride = () => false;
      await pumpHome(tester);
      final before = tester.getSize(find.byType(KiroFeaturedCard));
      // Only the card repaints while it changes.
      expect(
          find.ancestor(
              of: find.descendant(
                  of: find.byType(KiroSpotlightRotator<SmallAnimeDetail>),
                  matching: find.byType(AnimatedSwitcher)),
              matching: find.byType(RepaintBoundary)),
          findsWidgets);

      await tester.tap(dot(2, 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final cards = find.byType(KiroFeaturedCard);
      expect(cards, findsNWidgets(2));
      final outgoing = cards.first;
      final incoming = cards.last;
      final fades = [
        for (final o in tester.widgetList<Opacity>(
            find.descendant(of: incoming, matching: find.byType(Opacity))))
          o.opacity
      ];
      expect(fades.any((o) => o > 0 && o < 1), isTrue);
      final moves = tester.widgetList<Transform>(
          find.descendant(of: incoming, matching: find.byType(Transform)));
      expect(moves.any((t) => t.transform.getMaxScaleOnAxis() > 1.0), isTrue);
      expect(
          moves.any((t) =>
              t.transform.getTranslation().y > 0 &&
              t.transform.getTranslation().y <= kSpotlightTextRise),
          isTrue);
      double buttons(Finder card) => tester
          .widget<Opacity>(find
              .ancestor(
                  of: find.descendant(
                      of: card,
                      matching: find.byKey(const ValueKey('featured-play'))),
                  matching: find.byType(Opacity))
              .first)
          .opacity;
      expect(buttons(incoming), 1);
      expect(buttons(outgoing), 0);
      expect(tester.getSize(incoming), before);

      // Done inside the slide duration: one card, nothing faded or moved.
      await tester.pump(kSpotlightSlideDuration);
      await tester.pump();
      expect(find.byType(KiroFeaturedCard), findsOneWidget);
      expect(find.text('Overgeared'), findsNothing);
      expect(
          tester
              .widgetList<Opacity>(find.descendant(
                  of: find.byType(KiroFeaturedCard),
                  matching: find.byType(Opacity)))
              .where((o) => o.opacity < 1),
          isEmpty);
      expect(tester.getSize(find.byType(KiroFeaturedCard)), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the next slide\'s art is warmed at the card\'s width',
        (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            child: KiroSpotlightRotator<String>(
              items: const ['a', 'b', 'c'],
              keyOf: (s) => s,
              cardBuilder: (_, s) =>
                  SizedBox(key: ValueKey(s), height: 100, child: Text(s)),
              precache: (_, next, width) => calls.add('$next@$width'),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(calls, ['b@300.0']);
      await tester.tap(find.byKey(const ValueKey('featured-dot-1')));
      await tester.pump();
      await tester.pump(kSpotlightSlideDuration);
      await tester.pump();
      expect(calls, ['b@300.0', 'c@300.0']);
      // Once a slide: going back asks for nothing again.
      await tester.tap(find.byKey(const ValueKey('featured-dot-0')));
      await tester.pump();
      await tester.pump(kSpotlightSlideDuration);
      await tester.pump();
      expect(calls, ['b@300.0', 'c@300.0']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no spotlight at all: the section is absent', (tester) async {
      await pumpHome(tester, emptyHero: true);
      expect(find.text('Featured premiere'), findsNothing);
    });

    testWidgets('both catalogues down: an error card with Retry in its place',
        (tester) async {
      await pumpHome(tester, down: true);
      expect(find.text("Couldn't load anime"), findsOneWidget);
      expect(find.byType(KiroHomeError), findsOneWidget);
      expect(find.text('Featured premiere'), findsNothing);

      sources.$1.down = false;
      sources.$2.down = false;
      await tester.runAsync(() async {
        await tester.tap(find.text('Retry'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.byType(KiroFeaturedCard), findsOneWidget);
    });
  });

  group('Trending now', () {
    testWidgets('three 3:4 posters with badge, title and first genre',
        (tester) async {
      await pumpHome(tester);
      final tiles = find.byType(KiroTrendingTile);
      expect(tiles, findsNWidgets(3));
      expect(find.text('Fourth'), findsNothing);
      expect(find.text('Genre of Kaiju'), findsOneWidget);
      expect(
          find.descendant(of: tiles.first, matching: find.text('HINDI')),
          findsOneWidget);
      final poster = tester.getSize(find
          .descendant(of: tiles.first, matching: find.byType(AspectRatio))
          .first);
      expect(poster.width / poster.height, closeTo(3 / 4, 0.001));
      // Three across the page with 12 between.
      final a = tester.getRect(tiles.at(0));
      final b = tester.getRect(tiles.at(1));
      expect(b.left - a.right, closeTo(12, 0.001));
      expect(a.left, 16);
    });

    testWidgets('hidden under Sub/Dub, like the shelf it came from',
        (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('Sub/Dub').first);
      await tester.pump();
      expect(find.text('Trending now'), findsNothing);
    });

    test('badge by catalogue: HINDI, DUB with dubs, else SUB', () {
      expect(trendingBadge(_c('a', CatalogueId.hindi)), 'HINDI');
      expect(trendingBadge(_c('a', CatalogueId.anikoto, dub: 3)), 'DUB');
      expect(trendingBadge(_c('a', CatalogueId.anikoto)), 'SUB');
    });
  });

  group('chips', () {
    Color fillOf(WidgetTester tester, String label) {
      final box = tester.widget<AnimatedContainer>(find
          .ancestor(of: find.text(label), matching: find.byType(AnimatedContainer))
          .first);
      return (box.decoration! as BoxDecoration).color!;
    }

    testWidgets('All is selected (inverse-surface); Hindi selects and filters',
        (tester) async {
      await pumpHome(tester);
      expect(fillOf(tester, 'All'), KiroTokens.inverseSurface);
      expect(fillOf(tester, 'Hindi'), KiroTokens.surfaceContainer);

      await tester.tap(find.text('Hindi').first);
      await tester.pumpAndSettle();
      expect(filter.filter.value, LanguageFilter.hindi);
      expect(fillOf(tester, 'Hindi'), KiroTokens.inverseSurface);
      expect(fillOf(tester, 'All'), KiroTokens.surfaceContainer);
      // The featured card now shows the Hindi spotlight.
      expect(
          find.descendant(
              of: find.byType(KiroFeaturedCard),
              matching: find.text('Dandadan')),
          findsOneWidget);
    });

    testWidgets('Categories opens the genre picker and goes under Sub/Dub',
        (tester) async {
      var opened = 0;
      openCategoriesOverride = () => opened++;
      await pumpHome(tester);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      await tester.tap(find.text('Categories'));
      expect(opened, 1);

      await tester.tap(find.text('Sub/Dub').first);
      await tester.pumpAndSettle();
      expect(find.text('Categories'), findsNothing);
    });
  });

  group('helpers', () {
    test('episodeMinutes reads the usual duration strings', () {
      expect(episodeMinutes('24m'), 24);
      expect(episodeMinutes('23 min'), 23);
      expect(episodeMinutes('1h 30m'), 90);
      expect(episodeMinutes('24 min per ep'), 24);
      expect(episodeMinutes(''), isNull);
      expect(episodeMinutes(null), isNull);
    });

    test('resumeSubtitle: name, Episode n, time left only when known', () {
      expect(
          resumeSubtitle(
              episode: Episode(title: 'Rooftop Clash', order: 7),
              progress: 2 / 3,
              duration: '24m'),
          'Rooftop Clash · 8m left');
      expect(resumeSubtitle(episode: Episode(title: '', order: 4)),
          'Episode 4');
      expect(resumeSubtitle(episode: null), 'Resume');
    });

    test('featuredMeta: type and newest episode', () {
      final item = _c('X', CatalogueId.anikoto, type: 'tv');
      expect(featuredMeta(item, null), 'TV · Ep 1');
      expect(featuredMeta(item, _facts(item)), 'TV · Ep 14');
    });

    test('resumeEntries: in progress first, history deduped, capped', () {
      final e = resumeEntries(
        short: _c('A', CatalogueId.hindi),
        main: _anime('A'),
        history: [
          _c('A', CatalogueId.hindi),
          for (var i = 0; i < 20; i++) _c('H$i', CatalogueId.hindi),
        ],
      );
      expect(e.first.inProgress, isTrue);
      expect(e.length, 1 + kContinueMax);
      expect(e.where((x) => x.item.title == 'A').length, 1);
    });
  });

  group('TitleFactsCache', () {
    test('fetches once, at most two at a time, and remembers failures',
        () async {
      var inFlight = 0;
      var peak = 0;
      var calls = 0;
      final cache = TitleFactsCache(fetcher: (item) async {
        calls++;
        inFlight++;
        peak = inFlight > peak ? inFlight : peak;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        inFlight--;
        if (item.title == 'bad') throw 'nope';
        return _facts(item);
      });
      final items = [
        for (var i = 0; i < 5; i++) _c('t$i', CatalogueId.hindi),
        _c('bad', CatalogueId.hindi),
      ];
      for (final i in items) {
        cache.want(i);
        cache.want(i);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, 6);
      expect(peak, 2);
      expect(cache[items.first.detailUrl]!.firstGenre, 'Genre of t0');
      expect(cache.pending(items.last.detailUrl), isFalse);
      expect(cache.failed, contains(items.last.detailUrl));
    });

    test('round-trips through JSON', () {
      final f = _facts(_c('x', CatalogueId.hindi));
      final back = TitleFacts.fromJson(f.toJson());
      expect(back.synopsis, f.synopsis);
      expect(back.genres, f.genres);
      expect(back.latestEpisode, 14);
    });
  });
}
