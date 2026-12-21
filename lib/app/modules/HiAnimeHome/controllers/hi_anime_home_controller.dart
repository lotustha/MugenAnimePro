import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/genera.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/animatedRatingDialogue.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/title_facts.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';

class HiAnimeHomeController extends GetxController {
  HiAnimeHomeController({
    CatalogueSource Function(CatalogueId id)? sourceOf,
    HomeFilter? filter,
    GetStorage? box,
    Future<List<SmallAnimeDetail>> Function(String window)? bestFetcher,
    Future<TitleFacts> Function(SmallAnimeDetail item)? factsFetcher,
  })  : _bestFetcher = bestFetcher,
        _factsFetcher = factsFetcher,
        _sourceOf = sourceOf,
        _filterOverride = filter,
        _storage = box ?? GetStorage();

  final CatalogueSource Function(CatalogueId id)? _sourceOf;
  final HomeFilter? _filterOverride;
  final Future<List<SmallAnimeDetail>> Function(String window)? _bestFetcher;
  final Future<TitleFacts> Function(SmallAnimeDetail item)? _factsFetcher;
  final GetStorage _storage;

  /// Synopsis, genres and newest episode of the titles the designed
  /// sections show (Featured premiere, Trending now). See [TitleFacts].
  late final TitleFactsCache facts =
      TitleFactsCache(box: _storage, fetcher: _factsFetcher);

  /// The first catalogue load has finished (either way): an empty hero list
  /// after this hides Featured premiere rather than leaving its skeleton up.
  final RxBool feedSettled = false.obs;

  /// The same for the community trending list behind Trending now.
  final RxBool bestSettled = false.obs;

  ApiServiceProvider get _api => Get.find<ApiServiceProvider>();
  HomeFilter get _filter => _filterOverride ?? Get.find<HomeFilter>();
  CatalogueSource _source(CatalogueId id) =>
      (_sourceOf ?? Get.find<Catalogue>().sourceById)(id);

  // Raw per-catalogue shelves. Filtering happens in the getters below, so
  // switching the filter never costs a request.
  final RxList<SmallAnimeDetail> subHero = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> subRecent = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> subAdded = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> hinHero = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> hinRecent = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> hinCartoon = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> hinMovies = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> bestWeek = <SmallAnimeDetail>[].obs;
  final RxList<SmallAnimeDetail> bestMonth = <SmallAnimeDetail>[].obs;
  final RxList<Genres> genres = <Genres>[].obs;

  /// Both catalogues failed their last load and nothing (cache included) is
  /// on screen: the view swaps the empty billboard for a message and Retry.
  final RxBool homeFailed = false.obs;

  final RxInt inAppReviewCount = 0.obs;
  final RxInt appOpenCount = 0.obs;

  late final ScrollController scrollController;

  /// Cache key -> the JSON text of the rows last put on screen under it.
  ///
  /// Most landings bring back exactly what the cache already painted, and
  /// reassigning the lists anyway rebuilt the billboard and every shelf, and
  /// wrote the cache again, while the person had started to scroll. Compared
  /// with what is on SCREEN, not with the cache: an all-empty landing blanks
  /// the shelves but leaves the cache alone, so the two can differ.
  final Map<String, String> _shown = {};

  @override
  void onInit() {
    super.onInit();
    scrollController = ScrollController();
    if (Get.isRegistered<LocalStorageService>()) {
      appOpenCount.value =
          Get.find<LocalStorageService>().appOpeningCount.value;
    }
    _loadCachedAnime();
    _fetchAnimeOnline();
    _fetchBest();
  }

  @override
  void onReady() {
    super.onReady();
    // Rebuilt on entering home rather than continuously: the profile only
    // moves when someone favourites or rates something, and the shelf costs a
    // request per queried genre. refresh() never throws — a failed shelf is an
    // empty shelf, not a broken home page.
    if (Get.isRegistered<RecommendationService>()) {
      Get.find<RecommendationService>().refresh();
    }
    if (Get.find<LocalStorageService>().didDisplayInAppReview.value) return;
    if (appOpenCount.value % 10 == 0 && appOpenCount.value >= 10) {
      showFancyReviewDialog();
    }
  }

  @override
  void onClose() {
    scrollController.dispose();
    super.onClose();
  }

  Future<void> _loadCachedAnime() async {
    for (final id in CatalogueId.values) {
      final cached = _storage.read<List<dynamic>>(_cacheKey(id));
      if (cached == null) continue;
      try {
        _assign(id, [
          for (final row in cached)
            [for (final e in row as List) SmallAnimeDetail.fromJson(e)],
        ]);
        // The stored value itself, not the parsed cards: it was written by
        // the same toJson, so an identical landing encodes to the same text
        // (parsing turns a null type or ageRating into '').
        _shown[_cacheKey(id)] = jsonEncode(cached);
      } catch (e) {
        Get.log('Home cache ignored (${id.key}): $e');
      }
    }

    // Best-of shelves cache too, so they paint instantly on a warm start.
    for (final e
        in {'bestWeekList': bestWeek, 'bestMonthList': bestMonth}.entries) {
      final cached = _storage.read<List<dynamic>>(e.key);
      if (cached != null) {
        e.value.assignAll(
            cached.map((x) => SmallAnimeDetail.fromJson(x)).toList());
        _shown[e.key] = jsonEncode(cached);
      }
    }
  }

  /// Community trending shelves. Best-effort: a failed fetch leaves whatever
  /// was cached, and an empty result never clobbers a good cached list.
  /// Pull-to-refresh on the home tab: re-pulls everything the tab fetches on
  /// its own at startup — the home shelves, best-of-week/month, the live
  /// watch-party strip and the recommendation row — together, so the
  /// indicator stays until the slowest one lands. Each piece already
  /// swallows its own failure (a failed shelf keeps its last content), so
  /// this never throws into the RefreshIndicator.
  Future<void> refreshHome() async {
    await Future.wait<void>([
      _fetchAnimeOnline(),
      _fetchBest(),
      if (Get.isRegistered<WatchPartyListController>())
        Get.find<WatchPartyListController>().refreshParties(),
      if (Get.isRegistered<RecommendationService>())
        Get.find<RecommendationService>().refresh(),
    ]);
  }

  /// True when both windows got an answer. [keepOnEmpty] off (the 18+ mode
  /// just went OFF) lets an empty answer empty its shelf instead of leaving
  /// the titles fetched under the old mode on screen.
  Future<bool> _fetchBest({bool keepOnEmpty = true}) async {
    // Always fetched: visibility under Sub/Dub is the view's job
    // (showHindiShelves), so a filter switch never needs a request.
    Future<bool> load(
        String window, RxList<SmallAnimeDetail> into, String cacheKey) async {
      try {
        final list = await (_bestFetcher ??
            (w) => _api.getTrendingBest(window: w))(window);
        if (list.isNotEmpty || !keepOnEmpty) {
          final json = list.map((e) => e.toJson()).toList();
          final shown = jsonEncode(json);
          if (shown != _shown[cacheKey]) {
            into.assignAll(list);
            _shown[cacheKey] = shown;
            if (list.isNotEmpty) {
              WriteBehind.instance.put(_storage, cacheKey, json);
            }
          }
        }
        return true;
      } catch (_) {
        return false;
      }
    }

    final week = await load('week', bestWeek, 'bestWeekList');
    bestSettled.value = true;
    final month = await load('month', bestMonth, 'bestMonthList');
    return week && month;
  }

  /// Storage keys of the lists our own backend filters by 18+ mode: the
  /// Hindi home feed and the community trending windows. The anikoto feed
  /// comes from a host with no adult filter and is left alone.
  static List<String> get adultFilteredCacheKeys => [
        _cacheKey(CatalogueId.hindi),
        _cacheKey(CatalogueId.anikoto),
        'bestWeekList',
        'bestMonthList',
      ];

  /// Re-pulls what our backend filters after the viewer flips 18+ mode, so
  /// home shows the new set without a restart.
  ///
  /// The shelves keep their content while the answers load -- no skeleton
  /// flash. When the mode went OFF ([hideAdult]) nothing fetched under the
  /// old mode may stay: an empty answer empties its shelf, and a shelf whose
  /// fetch failed is emptied rather than left showing what the viewer just
  /// asked to hide. Turning it ON, a failed fetch keeps the (safe) shelf.
  Future<void> reloadForAdultModeChange({required bool hideAdult}) async {
    final results = await Future.wait<bool>([
      _fetchCatalogue(CatalogueId.hindi),
      _fetchBest(keepOnEmpty: !hideAdult),
      _fetchCatalogue(CatalogueId.anikoto),
    ]);
    if (hideAdult) {
      if (!results[0]) {
        for (final list in [hinHero, hinRecent, hinCartoon, hinMovies]) {
          list.clear();
        }
        _shown.remove(_cacheKey(CatalogueId.hindi));
      }
      if (!results[1]) {
        bestWeek.clear();
        bestMonth.clear();
        _shown.remove('bestWeekList');
        _shown.remove('bestMonthList');
      }
      if (!results[2]) {
        for (final list in [subHero, subRecent, subAdded]) {
          list.clear();
        }
        _shown.remove(_cacheKey(CatalogueId.anikoto));
      }
    }
    if (Get.isRegistered<RecommendationService>()) {
      await Get.find<RecommendationService>().refresh();
    }
  }

  static String _cacheKey(CatalogueId id) => 'homeFeed_${id.key}';

  /// Rows are `[hero, recent, added/cartoon, movies]`; see [CatalogueSource.home].
  /// A short payload fills what arrived and leaves the rest as it was.
  void _assign(CatalogueId id, List<List<SmallAnimeDetail>> rows) {
    final targets = id == CatalogueId.anikoto
        ? [subHero, subRecent, subAdded]
        : [hinHero, hinRecent, hinCartoon, hinMovies];
    for (var i = 0; i < targets.length && i < rows.length; i++) {
      targets[i].assignAll(rows[i]);
    }
  }

  /// Loads one catalogue. A failure leaves its shelves as they were (cached
  /// or empty) and never propagates: the other catalogue still renders.
  /// Returns whether the load succeeded.
  Future<bool> _fetchCatalogue(CatalogueId id) async {
    try {
      final feed = await _source(id).home();
      final rows = [for (final r in feed) r.cast<SmallAnimeDetail>().toList()];
      final json = [for (final r in rows) r.map((e) => e.toJson()).toList()];
      final shown = jsonEncode(json);
      final key = _cacheKey(id);
      // See [_shown]. The answer below is the same either way, so the
      // failure state is worked out as before.
      if (shown != _shown[key]) {
        _assign(id, rows);
        _shown[key] = shown;
        if (rows.any((r) => r.isNotEmpty)) {
          // A feed cache refills, so it waits in memory for the app to leave
          // the screen: four answers were four encodes of the whole box
          // while Home painted its shelves.
          WriteBehind.instance.put(_storage, key, json);
        }
      }
      return true;
    } catch (e) {
      Get.log('Home load failed (${id.key}): $e');
      return false;
    }
  }

  /// Both catalogues in parallel; each assigns as soon as it lands. While a
  /// retry is in flight the failure state gives way to the loading skeleton.
  Future<void> _fetchAnimeOnline() async {
    homeFailed.value = false;
    final ok = await Future.wait<bool>(
        [for (final id in CatalogueId.values) _fetchCatalogue(id)]);
    final nothingShown = [
      subHero, subRecent, subAdded, hinHero, hinRecent, hinCartoon, hinMovies,
    ].every((l) => l.isEmpty);
    homeFailed.value = !ok.contains(true) && nothingShown;
    feedSettled.value = true;
  }

  // ---- Filtered views (read inside Obx: they touch the filter and lists) ----

  // The chip narrowed by the Hindi switch: with Hindi off only Sub/Dub.
  LanguageFilter get _f => _filter.effective;

  List<MixedCard> _single(List<SmallAnimeDetail> l) =>
      [for (final e in l) MixedCard(e)];

  List<SmallAnimeDetail> get heroItems => switch (_f) {
        LanguageFilter.all =>
          alternate(subHero.toList(), hinHero.toList(), max: 10),
        LanguageFilter.subDub => subHero.toList(),
        LanguageFilter.hindi => hinHero.toList(),
      };

  List<MixedCard> get recentlyUpdated => switch (_f) {
        LanguageFilter.all =>
          dedupeDual(alternate(subRecent.toList(), hinRecent.toList())),
        LanguageFilter.subDub => _single(subRecent),
        LanguageFilter.hindi => _single(hinRecent),
      };

  List<MixedCard> get recentlyAdded =>
      _f.allows(CatalogueId.anikoto) ? _single(subAdded) : const [];

  List<MixedCard> get cartoon =>
      _f.allows(CatalogueId.hindi) ? _single(hinCartoon) : const [];

  List<MixedCard> get movies =>
      _f.allows(CatalogueId.hindi) ? _single(hinMovies) : const [];

  bool get showHindiShelves => _filter.showsHindi;
}

/// The live home controller, or null when none has been built: a fenix
/// registration that was never looked up (or was torn down) is left alone
/// rather than built just to be reloaded -- its first build reads the
/// (already cleared) caches and fetches under the new mode anyway.
HiAnimeHomeController? builtHomeControllerOrNull() =>
    Get.isRegistered<HiAnimeHomeController>() &&
            !Get.isPrepared<HiAnimeHomeController>()
        ? Get.find<HiAnimeHomeController>()
        : null;
