import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';

/// What plays when an episode finishes.
///
/// Auto-advance used to read `nextPlayingEpisode` alone, which is null on the
/// last episode of a season — so a binge stopped dead at every season boundary
/// even though the next season was already listed in the season chips.
///
/// Kept pure so the season-rollover rules are testable without a webview, a
/// backend, or GetX: the two interesting cases (last episode of a season, last
/// episode of the last season) are exactly the ones that are painful to reach
/// by hand on a device.
void main() {
  Episode ep(int order, {bool filler = false}) =>
      Episode(id: order, order: order, title: 'Episode $order', isFiller: filler);

  final s1 = Season(season: '1', link: 'anime/s1', title: 'Season 1');
  final s2 = Season(season: '2', link: 'anime/s2', title: 'Season 2');
  final s3 = Season(season: '3', link: 'anime/s3', title: 'Season 3');

  test('plays the next episode of the same season', () {
    final list = [ep(1), ep(2), ep(3)];
    final next = resolveUpNext(
      navList: list,
      current: list[1],
      seasons: [s1, s2],
      currentSeason: s1,
    );

    expect(next?.episode?.order, 2 + 1);
    expect(next?.season, isNull, reason: 'no season change is needed mid-season');
  });

  test('rolls over to the next season after the last episode', () {
    final list = [ep(1), ep(2)];
    final next = resolveUpNext(
      navList: list,
      current: list.last,
      seasons: [s1, s2, s3],
      currentSeason: s1,
    );

    expect(next?.season?.season, '2');
    expect(next?.episode, isNull,
        reason: "the new season's episode list still has to be fetched");
  });

  test('nothing follows the last episode of the last season', () {
    final list = [ep(1), ep(2)];
    final next = resolveUpNext(
      navList: list,
      current: list.last,
      seasons: [s1, s2],
      currentSeason: s2,
    );

    expect(next, isNull);
  });

  test('nothing follows the last episode when there are no seasons at all', () {
    final list = [ep(1)];
    expect(
      resolveUpNext(
          navList: list, current: list.last, seasons: [], currentSeason: null),
      isNull,
    );
  });

  test('an unknown current season does not roll over', () {
    final list = [ep(1)];
    expect(
      resolveUpNext(
        navList: list,
        current: list.last,
        seasons: [s1, s2],
        currentSeason: Season(season: '9', link: 'anime/s9'),
      ),
      isNull,
      reason: 'guessing a position in the season list would skip or repeat one',
    );
  });

  test('no current episode means nothing to advance from', () {
    expect(
      resolveUpNext(
          navList: [ep(1)], current: null, seasons: [s1], currentSeason: s1),
      isNull,
    );
  });

  test('an episode absent from the nav list does not advance', () {
    expect(
      resolveUpNext(
        navList: [ep(1), ep(2)],
        current: ep(7),
        seasons: [s1, s2],
        currentSeason: s1,
      ),
      isNull,
      reason: 'filler was hidden mid-episode; advancing from an unknown '
          'position would jump somewhere arbitrary',
    );
  });

  test('follows the nav list it is given, so hidden filler stays skipped', () {
    // The caller passes the same filler-filtered list the prev/next buttons
    // use; episode 2 is filler and simply is not in it.
    final list = [ep(1), ep(3)];
    final next = resolveUpNext(
      navList: list,
      current: list.first,
      seasons: [s1],
      currentSeason: s1,
    );

    expect(next?.episode?.order, 3);
  });

  test('matches the current season on link, not just number', () {
    // Two seasons can share a number across a franchise's re-releases; the
    // link is what actually identifies the row we loaded episodes from.
    final dup = Season(season: '1', link: 'anime/other-s1');
    final list = [ep(1)];
    final next = resolveUpNext(
      navList: list,
      current: list.last,
      seasons: [dup, s1, s2],
      currentSeason: s1,
    );

    expect(next?.season?.season, '2',
        reason: 'the duplicate number earlier in the list must not win');
  });
}
