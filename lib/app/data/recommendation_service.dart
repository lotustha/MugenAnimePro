import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../model/genera.dart';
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

/// Orders candidates by how well they match the profile.
///
/// [candidateGenres] maps a candidate to the liked genres it was found under, so
/// a title surfacing under several of them scores higher than one matching a
/// single stronger genre.
List<String> rankRecommendations({
  required Map<String, List<String>> candidateGenres,
  required Map<String, double> affinity,
  required Set<String> exclude,
  int limit = 20,
}) {
  // No profile means no honest recommendation. A shelf built from an empty
  // profile is an arbitrary list wearing a personalised label, which is worse
  // than showing no shelf at all.
  if (affinity.isEmpty) return const [];

  final scored = <String, double>{};
  for (final entry in candidateGenres.entries) {
    if (exclude.contains(entry.key)) continue;
    var score = 0.0;
    for (final g in entry.value) {
      score += affinity[g] ?? 0;
    }
    if (score > 0) scored[entry.key] = score;
  }

  final ranked = scored.entries.toList()
    ..sort((a, b) {
      final byScore = b.value.compareTo(a.value);
      return byScore != 0 ? byScore : a.key.compareTo(b.key);
    });
  return ranked.take(limit).map((e) => e.key).toList();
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
  /// the top few the affinity scores are mostly noise.
  static const _genresToQuery = 3;

  /// Ceiling on remembered titles. Far more than anyone's favourites list, but
  /// bounded so the per-open write cannot grow without limit.
  static const _maxCachedGenreEntries = 400;

  final recommendations = <SmallAnimeDetail>[].obs;
  final isLoading = false.obs;

  Map<String, List<String>> _genreCache = {};

  @override
  void onInit() {
    super.onInit();
    _loadGenreCache();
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
    if (isLoading.value) return;
    isLoading.value = true;
    try {
      await _rebuild();
    } catch (e) {
      debugPrint('[recommend] skipped: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> _rebuild() async {
    final storage = Get.find<LocalStorageService>();
    final favourites = storage.myAnimeList.toList();
    if (favourites.isEmpty) {
      recommendations.clear();
      return;
    }

    final affinity = genreAffinity(
      favouriteDetailUrls: favourites.map((a) => a.detailUrl).toList(),
      genresByDetailUrl: _genreCache,
      // Scores come from the rating cache only. Fetching one per favourite would
      // be a request each, and an unrated favourite already has a sane default.
      scoreByDetailUrl: _cachedScores(favourites),
    );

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

    final candidateGenres = <String, List<String>>{};
    final byUrl = <String, SmallAnimeDetail>{};

    // Fetched together, not in sequence. These are independent requests, and
    // awaiting them one at a time made the shelf cost three round trips of
    // latency on a connection where one already hurts.
    final queries = wanted
        .map((g) => MapEntry(g, Genres.globalGenresMap[g]))
        .where((e) => (e.value ?? '').isNotEmpty)
        .toList();

    final results = await Future.wait(
      queries.map((e) => _api
              .getSearchAnimeList(query: '', filterList: e.value!, page: 1)
              // One failing genre must not empty the whole shelf.
              .catchError((Object err) {
            debugPrint('[recommend] genre ${e.key} failed: $err');
            return <SmallAnimeDetail>[];
          })),
    );

    for (var i = 0; i < queries.length; i++) {
      for (final anime in results[i]) {
        if (anime.detailUrl.isEmpty) continue;
        byUrl[anime.detailUrl] = anime;
        (candidateGenres[anime.detailUrl] ??= <String>[]).add(queries[i].key);
      }
    }

    final ranked = rankRecommendations(
      candidateGenres: candidateGenres,
      affinity: affinity,
      exclude: exclude,
    );
    recommendations.assignAll(
        ranked.map((url) => byUrl[url]).whereType<SmallAnimeDetail>());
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
