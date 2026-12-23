import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/utils/episode_title.dart';

/// Review Focus 5: the show name is stripped only when it really is the show
/// name, never from a title that merely starts with the same letters.
void main() {
  const show = 'The Bad Guys: Breaking In';

  group('episodeDisplayTitle', () {
    test('show name plus the number reads as Episode n (spec bug 4)', () {
      expect(
        episodeDisplayTitle(Episode(order: 1, title: '$show 1'),
            showTitle: show),
        'Episode 1',
      );
    });

    test('show name plus a real title keeps the real title', () {
      expect(
        episodeDisplayTitle(Episode(order: 2, title: '$show - The Heist'),
            showTitle: show),
        'The Heist',
      );
    });

    test('the bare show name falls back to Episode n', () {
      expect(
        episodeDisplayTitle(Episode(order: 1, title: show), showTitle: show),
        'Episode 1',
      );
    });

    test('a bare season-episode code reads as Episode n (Hindi "1x5")', () {
      for (final code in [
        '1x5',
        '1X5',
        'S1E5',
        's01e05',
        'S1 E5',
        'S01 - E05',
        'Ep 5',
        'EP05',
        'Episode 5',
        'episode-5',
        '5',
        '$show 1x5',
      ]) {
        expect(
          episodeDisplayTitle(Episode(order: 5, title: code), showTitle: show),
          'Episode 5',
          reason: code,
        );
      }
    });

    test('a code with no order uses the code\'s episode number', () {
      expect(
        episodeDisplayTitle(Episode(title: '2x12'), showTitle: show),
        'Episode 12',
      );
    });

    test('a code followed by a real title keeps the real title', () {
      expect(
        episodeDisplayTitle(Episode(order: 5, title: '1x5 - The Heist'),
            showTitle: show),
        'The Heist',
      );
    });

    test('titles that merely contain digits are left alone', () {
      for (final t in ['Area 51', '1984', 'Mob Psycho 100', '2x Speed']) {
        expect(
          episodeDisplayTitle(Episode(order: 5, title: t), showTitle: show),
          t,
          reason: t,
        );
      }
    });

    test('a prefix that is not a whole word is left alone', () {
      expect(
        episodeDisplayTitle(Episode(order: 3, title: 'OnePiece Special'),
            showTitle: 'One'),
        'OnePiece Special',
      );
    });

    test('an unrelated title is unchanged', () {
      expect(
        episodeDisplayTitle(Episode(order: 4, title: 'A New Day'),
            showTitle: 'Naruto'),
        'A New Day',
      );
    });

    test('empty title falls back to the number, or plain Episode', () {
      expect(episodeDisplayTitle(Episode(order: 7, title: ''), showTitle: show),
          'Episode 7');
      expect(
          episodeDisplayTitle(Episode(order: 7), showTitle: show), 'Episode 7');
      expect(episodeDisplayTitle(Episode(title: '  '), showTitle: show),
          'Episode');
    });

    test('matching ignores case', () {
      expect(
        episodeDisplayTitle(
            Episode(order: 5, title: 'THE BAD GUYS: BREAKING IN: Payday'),
            showTitle: show),
        'Payday',
      );
      expect(
        episodeDisplayTitle(
            Episode(order: 5, title: 'the bad guys: breaking in 5'),
            showTitle: show),
        'Episode 5',
      );
    });

    test('a null order never matches the text "null"', () {
      expect(
        episodeDisplayTitle(Episode(title: '$show null'), showTitle: show),
        'null',
      );
      expect(
          episodeDisplayTitle(Episode(title: '$show 3'), showTitle: show), '3');
    });

    test('an empty show title strips nothing', () {
      expect(
        episodeDisplayTitle(Episode(order: 1, title: 'Pilot'), showTitle: ' '),
        'Pilot',
      );
    });
  });

  group('nowPlayingLine', () {
    test('season and episode, title dropped when it is just Episode n', () {
      expect(
        nowPlayingLine(
            seasonLabel: '1',
            episode: Episode(order: 1, title: 'Episode 1'),
            showTitle: 'X'),
        'S1  ·  E1',
      );
    });

    test('a real episode title is appended', () {
      expect(
        nowPlayingLine(
            seasonLabel: '1',
            episode: Episode(order: 1, title: 'Nora Inu'),
            showTitle: 'X'),
        'S1  ·  E1  ·  Nora Inu',
      );
    });

    test('no season label, no season part', () {
      expect(
        nowPlayingLine(
            seasonLabel: null,
            episode: Episode(order: 1, title: 'Episode 1'),
            showTitle: 'X'),
        'E1',
      );
    });

    test('a non-numeric season label is shown as it is', () {
      expect(
        nowPlayingLine(
            seasonLabel: 'Part 2',
            episode: Episode(order: 3, title: ''),
            showTitle: 'X'),
        'Part 2  ·  E3',
      );
    });

    test('the show-name title is stripped here too', () {
      expect(
        nowPlayingLine(
            episode: Episode(order: 1, title: 'The Bad Guys: Breaking In 1'),
            showTitle: show),
        'E1',
      );
    });

    test('nothing playing, empty line', () {
      expect(
          nowPlayingLine(seasonLabel: '1', episode: null, showTitle: 'X'), '');
    });
  });
}
