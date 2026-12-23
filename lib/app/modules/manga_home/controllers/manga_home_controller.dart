import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_recommend.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

/// The Manga tab: continue reading + streak, the curated rails, genres,
/// recommendations, the infinite popular grid, and the search state.
///
/// Recommendations ("Because you read X", "More in Genre") are built here
/// from the viewer's continue / history / readlist plus genre searches —
/// mugen_app's Riverpod providers, as one load. Genre-search results and
/// title details are cached for the controller's life; only the ones that
/// failed are fetched again on a refresh.
class MangaHomeController extends GetxController {
  MangaHomeController({
    MangaApi? api,
    GetStorage? box,
    Future<void> Function(String topic, bool subscribe)? setTopic,
    bool Function()? signedIn,
  })  : _injectedApi = api,
        _injectedBox = box,
        _setTopic = setTopic ?? MangaDetailController.fcmSetTopic,
        _signedIn = signedIn ?? _firebaseSignedIn;

  static bool _firebaseSignedIn() {
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  /// Whether a viewer is signed in (readlist actions need one).
  final bool Function() _signedIn;

  /// How many trending titles the spotlight card cycles through.
  static const spotlightMax = 5;

  /// New-chapter alerts for a title (FCM), as the detail page sets them.
  final Future<void> Function(String topic, bool subscribe) _setTopic;

  /// Key in the `manga` box holding the last good `home()` payload.
  static const homeCacheKey = 'manga_home_cache';

  final GetStorage? _injectedBox;
  GetStorage get _box => _injectedBox ?? GetStorage(MangaLocal.boxName);

  final MangaApi? _injectedApi;
  MangaApi get _api => _injectedApi ?? Get.find<MangaApi>();

  // ---- feeds ---------------------------------------------------------------

  final home = Rxn<MangaHomeData>();
  final homeLoading = false.obs;
  final homeError = false.obs;

  /// Popular page 1; pages 2…n come from [popularMore].
  final popularFirst = Rxn<MangaPage<MangaCard>>();
  final popularLoading = false.obs;
  final popularError = false.obs;

  late final popularMore = PagedController<MangaCard>(
    (page) => _api.popularPage(page: page),
    keyOf: (c) => c.slug,
    startPage: 2,
  );

  /// Null when signed out (the section hides).
  final continueEntries = Rxn<List<MangaContinueEntry>>();
  final streak = Rxn<MangaStreak>();
  final genres = <String>[].obs;

  /// The viewer's readlist; null while unknown or signed out (the
  /// spotlight's List button hides).
  final readlist = Rxn<List<ReadlistEntry>>();

  /// Readlist slugs with a change on its way (their List button waits).
  final readlistBusy = <String>{}.obs;

  /// Details of the titles the spotlight and Trending show (synopsis,
  /// genres), by slug; null when the lookup failed. Fetched on demand by
  /// [wantDetail].
  final details = <String, MangaDetail?>{}.obs;
  final _detailAsked = <String>{};

  // ---- recommendations -----------------------------------------------------

  final recExclude = Rxn<MangaRecExclude>();
  final recSeed = Rxn<MangaRecSeed>();
  final recTopGenre = RxnString();

  /// Raw genre-search results by [genreSeedKey]; exclusions are applied when
  /// a row is read, so the cache survives continue / readlist changes.
  final _recsByGenres = <String, List<MangaCard>>{}.obs;
  /// Detail lookups by slug, failed ones included (null) until the next
  /// refresh retries them — so one load never asks twice.
  final _details = <String, Future<MangaDetail?>>{};
  final _failedDetails = <String>{};

  // A refresh supersedes a recommendation load still in flight.
  int _generation = 0;
  Future<void> _recommendations = Future.value();

  /// Completes when the recommendation load the last refresh started is done
  /// (immediately if none started). For tests.
  Future<void> get recommendationsLoaded => _recommendations;

  // ---- search --------------------------------------------------------------

  final searching = false.obs;
  final query = MangaSearchQuery().obs;
  Timer? _debounce;

  @override
  void onInit() {
    super.onInit();
    _paintCachedHome();
    refreshAll();
  }

  @override
  void onClose() {
    _debounce?.cancel();
    popularMore.onDelete();
    super.onClose();
  }

  /// Reloads everything (pull to refresh). Completes once the curated feeds
  /// and popular page 1 are back; recommendations follow in the background,
  /// starting only once either feed has something on screen.
  Future<void> refreshAll() async {
    final gen = ++_generation;
    for (final slug in _failedDetails) {
      _details.remove(slug);
    }
    _failedDetails.clear();
    // A detail that failed is asked for again.
    _detailAsked
        .removeWhere((s) => details.containsKey(s) && details[s] == null);
    details.removeWhere((_, d) => d == null);
    final cont = _loadContinue();
    final list = _loadReadlist();
    unawaited(_loadStreak());
    unawaited(_loadGenres());
    popularMore.clear();

    var recsStarted = false;
    void startRecs() {
      if (recsStarted || gen != _generation) return;
      if (home.value == null && popularFirst.value == null) return;
      recsStarted = true;
      _recommendations = _loadRecommendations(cont, list, gen);
    }

    _recommendations = Future.value();
    await Future.wait([
      _loadHome().then((_) => startRecs()),
      _loadPopular().then((_) => startRecs()),
    ]);
  }

  /// Shows the last good home payload at once; the network refresh follows.
  void _paintCachedHome() {
    try {
      final cached = _box.read(homeCacheKey);
      if (cached is! Map) return;
      final data = MangaHomeData.fromJson(cached);
      if (!data.isEmpty) home.value = data;
    } catch (_) {}
  }

  Future<void> _loadHome() async {
    homeLoading.value = true;
    try {
      final data = await _api.home();
      home.value = data;
      homeError.value = false;
      if (!data.isEmpty) {
        try {
          // In memory now, on disk when the app leaves the screen: a write
          // here would encode the whole manga box as the rails paint.
          WriteBehind.instance.put(_box, homeCacheKey, data.toJson());
        } catch (_) {}
      }
    } catch (_) {
      homeError.value = true;
    } finally {
      homeLoading.value = false;
    }
  }

  Future<void> _loadPopular() async {
    popularLoading.value = true;
    try {
      popularFirst.value = await _api.popularPage();
      popularError.value = false;
    } catch (_) {
      popularError.value = true;
    } finally {
      popularLoading.value = false;
    }
  }

  /// Nothing to show and both feeds failed: one error card, one Retry.
  bool get allFailed =>
      home.value == null &&
      popularFirst.value == null &&
      homeError.value &&
      popularError.value;

  /// Reloads popular page 1 only (its own retry button).
  Future<void> retryPopular() => _loadPopular();

  Future<List<MangaContinueEntry>> _loadContinue() async {
    try {
      final list = await _api.continueReading();
      continueEntries.value = list;
      return list ?? const [];
    } catch (_) {
      return continueEntries.value ?? const [];
    }
  }

  Future<void> _loadStreak() async {
    try {
      streak.value = await _api.streak();
    } catch (_) {}
  }

  Future<void> _loadGenres() async {
    try {
      final list = await _api.genres();
      if (list.isNotEmpty) genres.assignAll(list);
    } catch (_) {}
  }

  /// Popular cards so far: page 1 then the pager's pages, de-duplicated.
  List<MangaCard> get popularItems {
    final seen = <String>{};
    return [
      for (final c in [...?popularFirst.value?.items, ...popularMore.items])
        if (seen.add(c.slug)) c,
    ];
  }

  bool get hasMorePopular {
    final first = popularFirst.value;
    return first != null &&
        first.hasNextPage &&
        popularMore.hasNext.value &&
        !popularMore.unsupported.value;
  }

  void loadMorePopular() {
    if (hasMorePopular) popularMore.loadMore();
  }

  /// Forgets a title's reading progress. False when the server refused.
  Future<bool> removeFromHistory(String slug) async {
    final ok = await _api.deleteHistory(slug);
    if (!ok) return false;
    final gen = ++_generation;
    final cont = _loadContinue();
    // The seed and exclusions follow the continue list.
    _recommendations = _loadRecommendations(
        cont, Future.value(readlist.value ?? const []), gen);
    return true;
  }

  // ---- spotlight -------------------------------------------------------------

  /// The titles the spotlight card cycles through: the head of Trending.
  List<MangaCard> get spotlightItems =>
      home.value?.trending.take(spotlightMax).toList(growable: false) ??
      const [];

  /// Asks once for [slug]'s detail (synopsis, genres), through the same
  /// cache the recommendations use. Safe to call from a build: the answer
  /// lands on a later frame.
  void wantDetail(String slug) {
    if (slug.isEmpty || !_detailAsked.add(slug)) return;
    _detail(slug).then((d) {
      if (!isClosed) details[slug] = d;
    });
  }

  /// Whether [slug]'s detail was asked for and has not landed yet.
  bool detailPending(String slug) =>
      _detailAsked.contains(slug) && !details.containsKey(slug);

  /// The continue entry for [slug], when the viewer is reading it.
  MangaContinueEntry? continueFor(String slug) =>
      continueEntries.value?.where((e) => e.slug == slug).firstOrNull;

  // ---- readlist --------------------------------------------------------------

  bool isListed(String slug) =>
      readlist.value?.any((e) => e.mangaId == slug) ?? false;

  /// Adds [m] to the readlist (plan to read) or takes it off, with the
  /// detail page's new-chapter alerts following the entry. Signed out it
  /// sends the viewer to sign in, as the detail page does, and answers
  /// null. False when the server refused.
  Future<bool?> toggleReadlist(MangaCard m) async {
    if (!_signedIn()) {
      Get.toNamed(Routes.LOGIN);
      return null;
    }
    if (!readlistBusy.add(m.slug)) return null;
    try {
      final listed = isListed(m.slug);
      final ok = listed
          ? await _api.removeFromReadlist(m.slug)
          : await _api.setReadlistStatus(m.slug, 'plan_to_read',
              title: m.title, thumbnail: m.thumbnail);
      if (!ok) return false;
      await _loadReadlist();
      unawaited(_setTopic(mangaTopicForSlug(m.slug), !listed)
          .catchError((Object _) {}));
      return true;
    } catch (_) {
      return false;
    } finally {
      readlistBusy.remove(m.slug);
    }
  }

  /// The readlist, kept on [readlist]. Empty on failure, keeping what was
  /// known.
  Future<List<ReadlistEntry>> _loadReadlist() async {
    try {
      final list = await _api.readlist();
      readlist.value = list;
      return list ?? const [];
    } catch (_) {
      return readlist.value ?? const [];
    }
  }

  // ---- recommendations -----------------------------------------------------

  /// "Because you read [recSeed]": hidden (empty) below [mangaRecMinCards],
  /// and while the seed, which the row is named after, is closed to the
  /// viewer (marked 18+, with 18+ mode off).
  List<MangaCard> get becauseRow {
    followMangaAdultLock();
    final ex = recExclude.value;
    final seed = recSeed.value;
    if (ex == null || seed == null) return const [];
    if (mangaTitleLocked(seed.slug)) return const [];
    final raw = _recsByGenres[genreSeedKey(seed.genres)] ?? const [];
    final row = ex.apply(raw, seed.slugs);
    return row.length < mangaRecMinCards ? const [] : row;
  }

  /// "More in [recTopGenre]", without what [becauseRow] already shows.
  List<MangaCard> get moreRow {
    final ex = recExclude.value;
    final genre = recTopGenre.value;
    if (ex == null || genre == null) return const [];
    final raw = _recsByGenres[genreSeedKey([genre])] ?? const [];
    final row = ex.apply(raw, [for (final c in becauseRow) c.slug]);
    return row.length < mangaRecMinCards ? const [] : row;
  }

  Future<void> _loadRecommendations(
      Future<List<MangaContinueEntry>> continueFuture,
      Future<List<ReadlistEntry>> readlistFuture,
      int gen) async {
    final cont = await continueFuture;
    final hist = await _history();
    final list = await readlistFuture;
    if (gen != _generation) return;

    // Suraj's slugs are mangabats' own and never change scheme, so a
    // readlist entry that already carries genres needs no detail (mugen_app
    // also fetched it to resolve old-scheme slugs). A detail's canonicalSlug,
    // when a server sends one, still joins the exclusion.
    final listGenres = {
      for (final e in list)
        if (e.genres.isNotEmpty) e.mangaId.trim(): e.genres,
    };
    final slugs =
        recentSlugs(continueEntries: cont, history: hist, readlist: list);
    final recent = await Future.wait(slugs.map((s) async {
      final known = listGenres[s];
      if (known != null) return MangaRecRecent(slug: s, genres: known);
      final d = await _detail(s);
      return MangaRecRecent(
        slug: s,
        genres: d?.genres ?? const [],
        canonicalSlug: d?.canonicalSlug,
      );
    }));

    final seed = await _seed(cont, hist);
    if (gen != _generation) return;
    final top = topGenre([for (final r in recent) r.genres]);

    recExclude.value = MangaRecExclude.from(
      continueEntries: cont,
      history: hist,
      readlist: list,
      canonicalSlugs: [for (final r in recent) r.canonicalSlug],
    );
    recSeed.value = seed;
    recTopGenre.value = top;

    await Future.wait([
      if (seed != null) _genreSearch(seed.genres),
      if (top != null) _genreSearch([top]),
    ]);
  }

  /// The most recent continue entry (else history) that is not closed to the
  /// viewer now, with its top two genres.
  Future<MangaRecSeed?> _seed(List<MangaContinueEntry> cont,
      List<MangaContinueEntry> hist) async {
    MangaContinueEntry? entry;
    MangaDetail? d;
    // The detail may be what says a title is 18+ ([_detail] marks it): the
    // next one is tried then.
    for (final e in [...cont, ...hist]) {
      if (mangaTitleLocked(e.slug)) continue;
      if (e.slug.trim().isEmpty) return null;
      final detail = await _detail(e.slug);
      if (mangaTitleLocked(e.slug)) continue;
      entry = e;
      d = detail;
      break;
    }
    if (entry == null || d == null) return null;
    final genres = pickSeedGenres(d.genres);
    if (genres.isEmpty) return null;
    return MangaRecSeed(
      slug: entry.slug,
      canonicalSlug: d.canonicalSlug,
      title: entry.title.trim().isNotEmpty ? entry.title : d.title,
      genres: genres,
    );
  }

  Future<List<MangaContinueEntry>> _history() async {
    try {
      return (await _api.history())?.items ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// A title's detail, cached; null on failure (retried by the next
  /// [refreshAll]).
  Future<MangaDetail?> _detail(String slug) =>
      _details[slug] ??= _api.detail(slug).then<MangaDetail?>((d) {
        // Only ever adds a mark: the title's own page settles the rest.
        if (d.isAdult) MangaAdultGate.loaded?.mark(slug, adult: true);
        return d;
      }, onError: (Object _) {
        _failedDetails.add(slug);
        return null;
      });

  /// One genre search, cached on success; a failure leaves the row hidden
  /// and is retried by the next refresh.
  Future<void> _genreSearch(List<String> genres) async {
    try {
      await genreRecs(genres);
    } catch (_) {}
  }

  /// Raw (unfiltered) genre-search results for [genres], from this session's
  /// cache or fetched and cached. Throws on failure, which is not cached, so
  /// the next call asks again. Shared with the detail page's "You may also
  /// like" rail.
  Future<List<MangaCard>> genreRecs(List<String> genres) async {
    final key = genreSeedKey(genres);
    if (key.isEmpty) return const [];
    final hit = _recsByGenres[key];
    if (hit != null) return hit;
    final page = await _api.searchPage(MangaSearchQuery(genres: genres));
    return _recsByGenres[key] = page.items;
  }

  // ---- search --------------------------------------------------------------

  void startSearch() => searching.value = true;

  void exitSearch() {
    _debounce?.cancel();
    searching.value = false;
    query.value = MangaSearchQuery();
  }

  /// Applies typed text after a short pause.
  void onQueryChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400),
        () => query.value = query.value.copyWith(q: text.trim()));
  }

  void clearQueryText() {
    _debounce?.cancel();
    query.value = query.value.copyWith(q: '');
  }

  void applyFilters(MangaSearchQuery next) {
    query.value = next;
    searching.value = true;
  }
}
