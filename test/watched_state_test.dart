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

    test('the source site is not part of the key', () {
      const key = '/episode/black-clover-1x12/';
      for (final link in [
        'https://animesky.app$key',
        'https://animesalt.cx$key',
        'http://animesky.top$key',
        '  https://animesalt.cx$key\n',
        key,
      ]) {
        expect(watchedKeyOf(Episode(id: 12, episodeLink: link)), key,
            reason: link);
      }
    });

    test('a Sub/Dub episode id is the key as it is', () {
      // That catalogue's episodeLink is an id, not a link: nothing to strip.
      const id = r'flaming-dodgeball-girl-danko-394e2$ep=1$id=8934';
      expect(watchedKeyOf(Episode(id: 1, episodeLink: id)), id);
      expect(watchedKeysOf([Episode(id: 1, episodeLink: id)]), {id});
    });

    test('a link that is only a site cannot be keyed', () {
      // With the site gone nothing is left to tell one such row from
      // another: a shared key would let one of them mark all of them watched.
      for (final link in ['https://animesky.app', 'https://animesalt.cx/']) {
        expect(watchedKeyOf(Episode(id: 3, episodeLink: link)), isNull,
            reason: link);
      }
      expect(watchedKeysOf([Episode(id: 3, episodeLink: 'https://x.app/')]),
          isEmpty);
    });
  });

  // The server sends the link it scraped, site included, and the source has
  // moved (animesky.top, animesky.app, animesalt.cx since 12-13). Phones keep
  // the links as they were saved, with no expiry, so an episode stored under
  // the old site has to count for the same episode under the new one:
  // otherwise the ticks, the dimming and the open padlock in the grid all
  // vanish the day the source moves, and the season forgets where it was.
  group('a source that moved site', () {
    Episode on(String host, int season, int order) => Episode(
          id: order,
          order: order,
          title: 'Episode $order',
          episodeLink: 'https://$host/episode/jujutsu-kaisen-${season}x$order/',
        );

    final stored = [on('animesky.app', 1, 20), on('animesky.top', 1, 3)];
    final watched = watchedKeysOf(stored);

    test('an episode watched on the old site is still watched', () {
      expect(isEpisodeWatched(on('animesalt.cx', 1, 20), watched), isTrue);
      expect(isEpisodeWatched(on('animesalt.cx', 1, 3), watched), isTrue);
    });

    test('and so is one the server sends as a bare path', () {
      final bare = Episode(
          id: 20, order: 20, episodeLink: '/episode/jujutsu-kaisen-1x20/');
      expect(isEpisodeWatched(bare, watched), isTrue);
      // The other way round too: stored bare, listed with a site.
      expect(
          isEpisodeWatched(on('animesalt.cx', 1, 20), watchedKeysOf([bare])),
          isTrue);
    });

    test('the move marks nothing that was not watched', () {
      expect(isEpisodeWatched(on('animesalt.cx', 1, 21), watched), isFalse);
      expect(isEpisodeWatched(on('animesalt.cx', 2, 20), watched), isFalse);
      expect(isEpisodeWatched(on('animesalt.cx', 1, 2), watched), isFalse);
    });

    test('the season resumes where it was left, across the move', () {
      final season = List.generate(24, (i) => on('animesalt.cx', 1, i + 1));
      expect(resumeTargetIn(season, watched)?.order, 20);
    });

    test('the stored row is the same episode, so it is replaced, not doubled',
        () {
      expect(
          sameStoredEpisode(
              on('animesky.app', 1, 20), on('animesalt.cx', 1, 20)),
          isTrue);
      expect(
          sameStoredEpisode(
              on('animesky.app', 1, 20), on('animesalt.cx', 2, 20)),
          isFalse);
      // What LocalStorageService.setWatchedEpisode does with the list.
      final list = [...stored];
      final again = on('animesalt.cx', 1, 20);
      list.removeWhere((e) => sameStoredEpisode(e, again));
      list.insert(0, again);
      expect(list.map((e) => e.episodeLink), [
        'https://animesalt.cx/episode/jujutsu-kaisen-1x20/',
        'https://animesky.top/episode/jujutsu-kaisen-1x3/',
      ]);
    });

    test('the same episode kept under two sites counts once', () {
      // Lists that already doubled before this was fixed.
      expect(
          watchedKeysOf([on('animesky.app', 1, 20), on('animesalt.cx', 1, 20)]),
          hasLength(1));
    });

    test('what is stored keeps the link the server gave', () {
      // Only the comparison leaves the site out. Nothing is rewritten on the
      // phone, so there is no migration to go wrong.
      final row = on('animesalt.cx', 1, 20);
      expect(Episode.fromJson(row.toJson()).episodeLink,
          'https://animesalt.cx/episode/jujutsu-kaisen-1x20/');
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
