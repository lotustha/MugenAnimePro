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
}
