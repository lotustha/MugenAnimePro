import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';

/// Recommendations are built from what someone has already chosen to keep.
///
/// The favourites list stores SmallAnimeDetail, which carries no genres — they
/// only exist on the detail response. So the profile is assembled from a local
/// genre cache that fills in as titles are opened, and everything downstream of
/// that is pure so it can be tested without a network, a cache, or GetX.
void main() {
  final genres = {
    '/a/naruto': ['Action', 'Adventure', 'Shounen'],
    '/a/bleach': ['Action', 'Adventure', 'Supernatural'],
    '/a/fruits': ['Romance', 'Slice of Life'],
  };

  // The shelf was empty for months: it asked for '<base url>1/page/1/', a
  // genre number glued onto the host name.
  group('genreListingPath', () {
    test('is the path the backend serves for that genre', () {
      expect(genreListingPath('Action'), '/category/genre/action');
      expect(genreListingPath('Sci-Fi'), '/category/genre/sci-fi');
      expect(genreListingPath('Slice of Life'), '/category/genre/slice-of-life');
      expect(genreListingPath(' Time Travel '), '/category/genre/time-travel');
    });

    test('nothing usable gives no path, so no request', () {
      expect(genreListingPath(''), '');
      expect(genreListingPath(' & '), '');
    });
  });

  group('genreAffinity', () {
    test('counts genres across favourites', () {
      final a = genreAffinity(
        favouriteDetailUrls: ['/a/naruto', '/a/bleach'],
        genresByDetailUrl: genres,
        scoreByDetailUrl: const {},
      );
      expect(a['Action'], 2.0, reason: 'shared by both favourites');
      expect(a['Shounen'], 1.0);
      expect(a.containsKey('Romance'), isFalse);
    });

    test('a favourite with no cached genres contributes nothing, and does not throw', () {
      final a = genreAffinity(
        favouriteDetailUrls: ['/a/naruto', '/a/not-cached-yet'],
        genresByDetailUrl: genres,
        scoreByDetailUrl: const {},
      );
      expect(a['Action'], 1.0);
      expect(a.length, 3, reason: 'only the cached title contributed');
    });

    test('a high rating counts for more than a low one', () {
      final loved = genreAffinity(
        favouriteDetailUrls: ['/a/fruits'],
        genresByDetailUrl: genres,
        scoreByDetailUrl: const {'/a/fruits': 5},
      );
      final tolerated = genreAffinity(
        favouriteDetailUrls: ['/a/fruits'],
        genresByDetailUrl: genres,
        scoreByDetailUrl: const {'/a/fruits': 1},
      );
      expect(loved['Romance']! > tolerated['Romance']!, isTrue);
    });

    test('a low rating still counts for something — they favourited it', () {
      final a = genreAffinity(
        favouriteDetailUrls: ['/a/fruits'],
        genresByDetailUrl: genres,
        scoreByDetailUrl: const {'/a/fruits': 1},
      );
      expect(a['Romance']! > 0, isTrue,
          reason: 'keeping a title on your list is itself a signal; a bad '
              'rating should damp the genre, never erase it');
    });

    test('no favourites means no profile', () {
      expect(
        genreAffinity(
            favouriteDetailUrls: const [],
            genresByDetailUrl: genres,
            scoreByDetailUrl: const {}),
        isEmpty,
      );
    });
  });

  group('topGenres', () {
    test('returns the strongest first, capped', () {
      final top = topGenres(
          {'Action': 5.0, 'Romance': 1.0, 'Comedy': 3.0, 'Horror': 0.5},
          limit: 2);
      expect(top, ['Action', 'Comedy']);
    });

    test('ties break deterministically so the shelf does not reshuffle', () {
      final a = topGenres({'Beta': 2.0, 'Alpha': 2.0}, limit: 2);
      final b = topGenres({'Alpha': 2.0, 'Beta': 2.0}, limit: 2);
      expect(a, b, reason: 'same profile must always give the same order');
    });
  });

  group('rankRecommendations', () {
    final affinity = {'Action': 3.0, 'Romance': 1.0};

    test('scores a candidate by the affinity of the genres it came from', () {
      final ranked = rankRecommendations(
        candidateGenres: {
          '/a/one-piece': ['Action'],
          '/a/toradora': ['Romance'],
        },
        affinity: affinity,
        exclude: const {},
      );
      expect(ranked.first, '/a/one-piece');
    });

    test('a candidate matching several liked genres outranks one that matches a single stronger genre', () {
      final ranked = rankRecommendations(
        candidateGenres: {
          '/a/both': ['Action', 'Romance'],
          '/a/action-only': ['Action'],
        },
        affinity: affinity,
        exclude: const {},
      );
      expect(ranked.first, '/a/both');
    });

    test('never recommends something already favourited or watched', () {
      final ranked = rankRecommendations(
        candidateGenres: {
          '/a/seen': ['Action'],
          '/a/fresh': ['Action'],
        },
        affinity: affinity,
        exclude: {'/a/seen'},
      );
      expect(ranked, ['/a/fresh'],
          reason: 'recommending what someone already keeps on their list is '
              'the fastest way to make the shelf look broken');
    });

    test('respects the limit', () {
      final many = {for (var i = 0; i < 50; i++) '/a/$i': ['Action']};
      expect(
        rankRecommendations(
                candidateGenres: many, affinity: affinity, exclude: const {}, limit: 10)
            .length,
        10,
      );
    });

    test('an empty profile recommends nothing rather than everything', () {
      final ranked = rankRecommendations(
        candidateGenres: {'/a/x': ['Action']},
        affinity: const {},
        exclude: const {},
      );
      expect(ranked, isEmpty,
          reason: 'with no signal, a shelf of arbitrary titles is worse than '
              'no shelf — it looks personalised but is not');
    });

    test('ties break deterministically', () {
      final c = {'/a/b': ['Action'], '/a/a': ['Action']};
      expect(
        rankRecommendations(candidateGenres: c, affinity: affinity, exclude: const {}),
        rankRecommendations(candidateGenres: c, affinity: affinity, exclude: const {}),
      );
    });
  });

  group('weighByRarity', () {
    test('a genre half the catalogue has counts for less than a rare one', () {
      final w = weighByRarity(
          {'Fantasy': 1, 'Mystery': 1, 'Thriller': 1, 'Shounen': 1});
      expect(topGenres(w, limit: 4),
          ['Shounen', 'Thriller', 'Mystery', 'Fantasy']);
    });

    test('a clear taste for a common genre still wins', () {
      final w = weighByRarity({'Action': 9, 'Romance': 1});
      expect(topGenres(w, limit: 1), ['Action']);
    });
  });

  group('prefersAnime', () {
    bool prefers(List<String> urls) =>
        prefersAnime(favouriteDetailUrls: urls, genresByDetailUrl: const {
          'anime': ['Action', 'Shounen'],
          'anime2': ['Slice of Life'],
          'cartoon': ['Action', 'Family'],
        });

    test('goes by the majority of the titles whose genres are known', () {
      expect(prefers(['anime', 'anime2', 'cartoon', 'unknown']), isTrue);
      expect(prefers(['anime', 'cartoon']), isFalse);
      expect(prefers(['cartoon']), isFalse);
      expect(prefers(['unknown']), isFalse);
    });
  });

  test('communityScore: many good votes beat one perfect vote', () {
    expect(communityScore(average: 4.6, count: 314),
        greaterThan(communityScore(average: 5, count: 1)));
    expect(communityScore(average: 1, count: 50),
        lessThan(communityScore(average: 0, count: 0)));
  });

  group('rankRecommendations, equal matches', () {
    List<String> rank(Map<String, List<String>> c,
            {Map<String, double> scores = const {}, bool animeFirst = false}) =>
        rankRecommendations(
          candidateGenres: c,
          affinity: const {'Fantasy': 2, 'Shounen': 1},
          exclude: const {},
          communityScores: scores,
          animeFirst: animeFirst,
        );

    test('go to the better rated, then to the listing order, not A to Z', () {
      final c = {
        '/a/zeta': ['Fantasy'],
        '/a/alpha': ['Fantasy'],
        '/a/liked': ['Fantasy'],
      };
      expect(rank(c, scores: {'/a/liked': 4.5}),
          ['/a/liked', '/a/zeta', '/a/alpha']);
    });

    test('anime comes first only for someone whose list is mostly anime', () {
      final c = {
        '/a/barbie': ['Fantasy'],
        '/a/naruto': ['Shounen'],
      };
      expect(rank(c, animeFirst: true), ['/a/naruto', '/a/barbie']);
      expect(rank(c), ['/a/barbie', '/a/naruto']);
    });
  });
}
