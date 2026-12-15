import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';

/// Which episodes count as watched, and where a season resumes.
///
/// Watched state used to key on the episode's order number, per anime, with no
/// season in the key at all. The backend fills `Episode.id` with that same order
/// number, so "12" named the twelfth episode of every season of every title.
///
/// Finishing season 1 therefore marked season 2's first twelve episodes watched,
/// resumed the viewer at season 2 episode 12 instead of episode 1, unlocked
/// ad-gated episodes nobody had paid for, and — because the stored list deduped
/// on id — deleted season 1's record the moment the same number was watched in
/// season 2.
///
/// Kept pure so the rules are testable without storage, a webview or GetX.
void main() {
  Episode ep(int season, int order) => Episode(
        // id IS the order number off the wire. That is the whole problem, so
        // the fixtures reproduce it rather than tidying it away.
        id: order,
        order: order,
        title: 'Episode $order',
        episodeLink: '/episode/black-clover-${season}x$order/',
      );

  List<Episode> season(int s, int count) =>
      List.generate(count, (i) => ep(s, i + 1));

  group('watchedKeysOf', () {
    test('keys on the episode path, not the order number', () {
      expect(watchedKeysOf([ep(1, 12)]), {'/episode/black-clover-1x12/'});
    });

    test('an entry with no path cannot be keyed', () {
      // History written before episodeLink was stored. It reads as unwatched
      // rather than as "every episode with this number, everywhere".
      expect(watchedKeysOf([Episode(id: 3, order: 3)]), isEmpty);
      expect(watchedKeysOf([Episode(id: 3, order: 3, episodeLink: '  ')]),
          isEmpty);
    });
  });

  group('isEpisodeWatched', () {
    final watched = watchedKeysOf(season(1, 12));

    test('the episodes actually watched are watched', () {
      expect(isEpisodeWatched(ep(1, 12), watched), isTrue);
      expect(isEpisodeWatched(ep(1, 1), watched), isTrue);
    });

    test('the same numbers in another season are NOT watched', () {
      // The bug, stated directly: finishing season 1 must not tick off season 2.
      for (final e in season(2, 12)) {
        expect(isEpisodeWatched(e, watched), isFalse,
            reason: 'season 2 episode ${e.order} should be unwatched');
      }
    });

    test('an unwatched later episode of the same season stays unwatched', () {
      expect(isEpisodeWatched(ep(1, 13), watched), isFalse);
    });
  });

  group('resumeTargetIn', () {
    test('resumes at the highest episode watched IN THIS season', () {
      final watched = watchedKeysOf([ep(1, 1), ep(1, 2), ep(1, 3)]);
      expect(resumeTargetIn(season(1, 12), watched)?.order, 3);
    });

    test('a season with nothing watched in it has no resume point', () {
      // This is what made season 2 open on episode 12: every one of its first
      // twelve episodes matched season 1's order numbers, so the "highest
      // watched" search ran to the top of the season.
      final watched = watchedKeysOf(season(1, 12));
      expect(resumeTargetIn(season(2, 12), watched), isNull);
    });

    test('ignores order and reads the list in any order', () {
      final watched = watchedKeysOf([ep(1, 5)]);
      final reversed = season(1, 12).reversed.toList();
      expect(resumeTargetIn(reversed, watched)?.order, 5);
    });

    test('no history at all means no resume point', () {
      expect(resumeTargetIn(season(1, 12), <String>{}), isNull);
    });
  });

  group('sameStoredEpisode', () {
    test('the same path is the same episode', () {
      expect(sameStoredEpisode(ep(1, 5), ep(1, 5)), isTrue);
    });

    test('the same number in another season is a different episode', () {
      // The dedupe that deleted history: storing season 2 episode 5 removed
      // season 1 episode 5, because both carry id 5.
      expect(sameStoredEpisode(ep(1, 5), ep(2, 5)), isFalse);
    });

    test('falls back to id only when neither side has a path', () {
      final legacy = Episode(id: 5, order: 5);
      expect(sameStoredEpisode(legacy, Episode(id: 5, order: 5)), isTrue);
      // A pathless legacy row must not swallow a real one.
      expect(sameStoredEpisode(legacy, ep(2, 5)), isFalse);
    });
  });
}
