import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../model/small_anime_detail.dart';
import 'api_service_provider.dart';
import 'api_transport.dart';
import 'rating_service.dart';
import 'storage_service_provider.dart';

// ── Pure profile logic ───────────────────────────────────────────────────────
//
// Free of storage, network and GetX so the ranking rules can be tested
// directly. Everything below the second heading is plumbing around these three.

/// Weight one favourite contributes, given how its owner rated it.
///
/// Unrated favourites weigh 1.0. A rating shifts that between 0.5 and 1.5, so a
/// loved title pulls its genres up and a tolerated one pulls less — but never to
/// zero, because keeping something on your list is itself a signal. A 1-star
/// favourite is a contradiction to damp, not to obey.
double _favouriteWeight(int? score) {
  if (score == null) return 1.0;
  final clamped = score.clamp(1, 5);
  return 0.5 + (clamped - 1) / 4.0;
}

/// How strongly each genre features in what someone has chosen to keep.
///
/// [genresByDetailUrl] is the local cache, which fills in as titles are opened.
/// A favourite never opened on this device contributes nothing rather than
/// blocking the whole profile.
Map<String, double> genreAffinity({
  required List<String> favouriteDetailUrls,
  required Map<String, List<String>> genresByDetailUrl,
  required Map<String, int> scoreByDetailUrl,
}) {
  final affinity = <String, double>{};
  for (final url in favouriteDetailUrls) {
    final genres = genresByDetailUrl[url];
    if (genres == null || genres.isEmpty) continue;
    final weight = _favouriteWeight(scoreByDetailUrl[url]);
    for (final g in genres) {
      affinity[g] = (affinity[g] ?? 0) + weight;
    }
  }
  return affinity;
}

/// Genres so common here that sharing one says little about taste. Counted in
/// the live catalogue on 2026-12-24: each covers about 350 titles, cartoons and
/// family films included, where Thriller covers 15 and Isekai 38.
const _broadGenres = {'action', 'adventure', 'comedy', 'fantasy'};

/// In between (80 to 250 titles, still mixing anime with everything else).
const _commonGenres = {
  'animation',
  'drama',
  'family',
  'kids',
  'mystery',
  'sci-fi',
};

/// Genres that in this catalogue are practically only given to anime (same
/// count: at most a stray cartoon in each). Listings do not say what is anime
/// and what is a cartoon, and many cartoon films are in neither category, so
/// this is what tells them apart.
const _animeGenres = {
  'gourmet',
  'isekai',
  'josei',
  'martial arts',
  'psychological',
  'romance',
  'school',
  'seinen',
  'shoujo',
  'shounen',
  'slice of life',
  'sports',
  'supernatural',
  'suspense',
  'thriller',
};

bool _isAnimeGenre(String genre) =>
    _animeGenres.contains(genre.trim().toLowerCase());

/// [affinity] with common genres counting for less.
///
/// Without it a Death Note fan was a Fantasy fan first, and the shelf opened
/// with Barbie films.
Map<String, double> weighByRarity(Map<String, double> affinity) =>
    affinity.map((genre, value) {
      final g = genre.trim().toLowerCase();
      final weight = _broadGenres.contains(g)
          ? 0.35
          : _commonGenres.contains(g)
              ? 0.6
              : 1.0;
      return MapEntry(genre, value * weight);
    });

/// Whether most of the favourites whose genres are known are anime.
bool prefersAnime({
  required Iterable<String> favouriteDetailUrls,
  required Map<String, List<String>> genresByDetailUrl,
}) {
  var known = 0;
  var anime = 0;
  for (final url in favouriteDetailUrls) {
    final genres = genresByDetailUrl[url];
    if (genres == null || genres.isEmpty) continue;
    known++;
    if (genres.any(_isAnimeGenre)) anime++;
  }
  return anime * 2 > known;
}

/// A community rating as one number to sort by. A few votes barely move it from
/// the middle, so one five-star vote does not beat 300 votes averaging 4.6.
double communityScore({required double average, required int count}) =>
    count <= 0 ? 3.5 : (average * count + 3.5 * 10) / (count + 10);

/// The genres worth spending a request on, strongest first.
///
/// Ties break on name so the same profile always yields the same shelf; a
/// recommendation row that reorders itself on every open reads as broken.
List<String> topGenres(Map<String, double> affinity, {int limit = 3}) {
  final entries = affinity.entries.toList()
    ..sort((a, b) {
      final byScore = b.value.compareTo(a.value);
      return byScore != 0 ? byScore : a.key.compareTo(b.key);
    });
  return entries.take(limit).map((e) => e.key).toList();
}

/// The backend's listing for a genre, by the name a title's detail page gives
/// it: 'Slice of Life' is `/category/genre/slice-of-life`. Empty for a name
/// with nothing usable in it.
///
/// Built from the name, not looked up: `Genres.globalGenresMap` holds the
/// numeric ids of a source this backend no longer uses, and has no entry for
/// many genres it serves (Suspense, Gourmet, Time Travel).
String genreListingPath(String genre) {
  final slug = genre
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? '' : '/category/genre/$slug';
}

/// Orders candidates by how well they match the profile.
///
/// [candidateGenres] maps a candidate to the liked genres it was found under, so
/// a title surfacing under several of them scores higher than one matching a
/// single stronger genre.
///
/// Equal matches are common, and go to the better [communityScores] entry, then
/// to the order of [candidateGenres] (the listings' own, newest first). With
/// [animeFirst], titles found under an anime genre come before the rest.
List<String> rankRecommendations({
  required Map<String, List<String>> candidateGenres,
  required Map<String, double> affinity,
  required Set<String> exclude,
  Map<String, double> communityScores = const {},
  bool animeFirst = false,
  int limit = 20,
}) {
  // No profile means no honest recommendation. A shelf built from an empty
  // profile is an arbitrary list wearing a personalised label, which is worse
  // than showing no shelf at all.
  if (affinity.isEmpty) return const [];

  final unrated = communityScore(average: 0, count: 0);
  final scored =
      <({String url, bool anime, double match, double rating, int order})>[];
  var order = 0;
  for (final entry in candidateGenres.entries) {
    order++;
    if (exclude.contains(entry.key)) continue;
    var match = 0.0;
    for (final g in entry.value) {
      match += affinity[g] ?? 0;
    }
    if (match <= 0) continue;
    scored.add((
      url: entry.key,
      anime: entry.value.any(_isAnimeGenre),
      match: match,
      rating: communityScores[entry.key] ?? unrated,
      order: order,
    ));
  }

  scored.sort((a, b) {
    if (animeFirst && a.anime != b.anime) return a.anime ? -1 : 1;
    // Sums of the same weights in another order differ in the last digit.
    if ((a.match - b.match).abs() > 1e-9) return b.match.compareTo(a.match);
    final byRating = b.rating.compareTo(a.rating);
    return byRating != 0 ? byRating : a.order.compareTo(b.order);
  });
  return scored.take(limit).map((e) => e.url).toList();
}

// ── Service ──────────────────────────────────────────────────────────────────

/// Builds the "Recommended for you" shelf from the user's own favourites.
///
/// Deliberately client-side: the genre listings it draws from are endpoints the
/// app already calls, so this needs no backend change and no deploy. The one
/// thing it must persist is a detailUrl → genres cache, because favourites store
/// [SmallAnimeDetail], which carries no genres.
class RecommendationService extends GetxService {
  final _storage = GetStorage();
  final ApiServiceProvider _api = Get.find<ApiServiceProvider>();

  static const _genreCacheKey = 'animeGenreCache';

  /// Cap on genres queried per rebuild. Each is a network round trip, and past
  /// the top few the affinity scores are mostly noise. Five covers nearly all
  /// of one title's genres, which is what a short list has to go on.
  static const _genresToQuery = 5;

  /// Ceiling on remembered titles. Far more than anyone's favourites list, but
  /// bounded so the per-open write cannot grow without limit.
  static const _maxCachedGenreEntries = 400;

  final recommendations = <SmallAnimeDetail>[].obs;
  final isLoading = false.obs;

  Map<String, List<String>> _genreCache = {};

  /// What the shelf on screen was built from; null when it was not built.
  String? _builtFrom;
  bool _refreshAgain = false;
  Worker? _listWorker;

  @override
  void onInit() {
    super.onInit();
    _loadGenreCache();
    // Adding or removing a title moves the profile, so the shelf follows.
    // Debounced: clearing or syncing a list changes it many times in a row.
    if (Get.isRegistered<LocalStorageService>()) {
      _listWorker = debounce(
        Get.find<LocalStorageService>().myAnimeList,
        (_) => refreshIfProfileChanged(),
        time: const Duration(milliseconds: 800),
      );
    }
  }

  @override
  void onClose() {
    _listWorker?.dispose();
    super.onClose();
  }

  /// The favourites and the genres known for them: all the shelf depends on
  /// that changes while the app is open.
  String _profileKey() => Get.find<LocalStorageService>()
      .myAnimeList
      .map((a) => '${a.detailUrl}=${_genreCache[a.detailUrl]?.join(',') ?? ''}')
      .join('|');

  /// Rebuilds the shelf only if the list it was built from is no longer the
  /// viewer's list, so the sync at launch does not fetch everything twice.
  Future<void> refreshIfProfileChanged() async {
    if (!isLoading.value && _builtFrom == _profileKey()) return;
    await refresh();
  }

  void _loadGenreCache() {
    final raw = _storage.read(_genreCacheKey);
    if (raw is! Map) return;
    _genreCache = raw.map(
      (k, v) =>
          MapEntry(k.toString(), List<String>.from(v as List? ?? const [])),
    );
  }

  /// Records the genres of a title the user just opened.
  ///
  /// This is how the cache fills: browsing is what teaches the app what a
  /// favourite actually is. Called from the anime detail controller.
  void noteGenres(String detailUrl, List<String> genres) {
    if (detailUrl.isEmpty || genres.isEmpty) return;
    // Unchanged entries return before touching disk: this runs on every anime
    // opened, and the whole map is serialised on each write.
    if (listEquals(_genreCache[detailUrl], genres)) return;

    // Re-inserting moves an entry to the end, so the oldest genuinely falls out
    // first. Without a bound this map grows for the life of the install and the
    // per-open write grows with it -- a slow leak that shows up as a hitch when
    // opening a title, which is the worst possible place for one.
    _genreCache.remove(detailUrl);
    _genreCache[detailUrl] = genres;
    while (_genreCache.length > _maxCachedGenreEntries) {
      _genreCache.remove(_genreCache.keys.first);
    }
    // In memory now, on disk with the next write to this box or when the
    // app leaves the screen. This runs as a title's details land, and a
    // write would encode the whole box on that frame.
    WriteBehind.instance.put(_storage, _genreCacheKey, _genreCache);
  }

  /// Rebuilds the shelf. Never throws — a failed shelf is an empty shelf, not a
  /// broken home page.
  Future<void> refresh() async {
    if (isLoading.value) {
      // The list may have changed since the running rebuild read it.
      _refreshAgain = true;
      return;
    }
    isLoading.value = true;
    try {
      await _rebuild();
    } catch (e) {
      debugPrint('[recommend] skipped: $e');
    } finally {
      isLoading.value = false;
    }
    if (_refreshAgain) {
      _refreshAgain = false;
      await refreshIfProfileChanged();
    }
  }

  Future<void> _rebuild() async {
    final storage = Get.find<LocalStorageService>();
    final favourites = storage.myAnimeList.toList();
    final builtFrom = _profileKey();
    _builtFrom = null;
    if (favourites.isEmpty) {
      _builtFrom = builtFrom;
      recommendations.clear();
      return;
    }

    final affinity = weighByRarity(genreAffinity(
      favouriteDetailUrls: favourites.map((a) => a.detailUrl).toList(),
      genresByDetailUrl: _genreCache,
      // Scores come from the rating cache only. Fetching one per favourite would
      // be a request each, and an unrated favourite already has a sane default.
      scoreByDetailUrl: _cachedScores(favourites),
    ));

    final wanted = topGenres(affinity, limit: _genresToQuery);
    if (wanted.isEmpty) {
      recommendations.clear();
      return;
    }

    // Anything already on a list or in history is excluded: recommending what
    // someone already watches is the fastest way to make the shelf look broken.
    final exclude = <String>{
      ...favourites.map((a) => a.detailUrl),
      ...storage.myWatchedHistoryList.map((a) => a.detailUrl),
    };

    // By name too: the catalogue has some titles under two addresses.
    String nameOf(SmallAnimeDetail a) => a.title.trim().toLowerCase();
    final seenNames = <String, String>{
      for (final a in favourites) nameOf(a): a.detailUrl,
      for (final a in storage.myWatchedHistoryList) nameOf(a): a.detailUrl,
    };

    final candidateGenres = <String, List<String>>{};
    final byUrl = <String, SmallAnimeDetail>{};

    // Fetched together, not in sequence. These are independent requests, and
    // awaiting them one at a time made the shelf cost three round trips of
    // latency on a connection where one already hurts.
    final queries = wanted
        .map((g) => MapEntry(g, genreListingPath(g)))
        .where((e) => e.value.isNotEmpty)
        .toList();

    final results = await Future.wait(
      queries.map((e) => _api
              .getSearchAnimeList(query: '', filterList: e.value, page: 1)
              // One failing genre must not empty the whole shelf.
              .catchError((Object err) {
            debugPrint('[recommend] genre ${e.key} failed: $err');
            return <SmallAnimeDetail>[];
          })),
    );

    for (var i = 0; i < queries.length; i++) {
      for (final anime in results[i]) {
        if (anime.detailUrl.isEmpty) continue;
        final first = seenNames.putIfAbsent(nameOf(anime), () => anime.detailUrl);
        if (first != anime.detailUrl) continue;
        byUrl[anime.detailUrl] = anime;
        (candidateGenres[anime.detailUrl] ??= <String>[]).add(queries[i].key);
      }
    }

    final ranked = rankRecommendations(
      candidateGenres: candidateGenres,
      affinity: affinity,
      exclude: exclude,
      communityScores: await _communityScores(candidateGenres.keys),
      animeFirst: prefersAnime(
        favouriteDetailUrls: favourites.map((a) => a.detailUrl),
        genresByDetailUrl: _genreCache,
      ),
    );
    // Nothing answered (offline): keep the shelf that is there, try again on
    // the next refresh.
    if (candidateGenres.isEmpty) return;
    recommendations.assignAll(
        ranked.map((url) => byUrl[url]).whereType<SmallAnimeDetail>());
    _builtFrom = builtFrom;
  }

  /// One request for all candidates. Only settles ties, so a slow or failed
  /// answer costs nothing but the order of equal matches.
  Future<Map<String, double>> _communityScores(Iterable<String> urls) async {
    if (urls.isEmpty || !Get.isRegistered<RatingService>()) return const {};
    try {
      final ratings = await Get.find<RatingService>()
          .bulkFor(targetType: 'anime', ids: urls.toList())
          .timeout(const Duration(seconds: 6));
      return ratings.map((url, r) =>
          MapEntry(url, communityScore(average: r.average, count: r.count)));
    } catch (_) {
      return const {};
    }
  }

  Map<String, int> _cachedScores(List<SmallAnimeDetail> favourites) {
    final scores = <String, int>{};
    if (!Get.isRegistered<RatingService>()) return scores;
    final ratings = Get.find<RatingService>();
    for (final a in favourites) {
      final mine =
          ratings.cachedMyScore(targetType: 'anime', targetId: a.detailUrl);
      if (mine != null) scores[a.detailUrl] = mine;
    }
    return scores;
  }
}
