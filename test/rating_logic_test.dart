import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/rating_service.dart';

/// Two failures this guards, both of which are invisible in a debug run and
/// expensive in production.
///
/// 1. A provisional average shown as if it were settled. With this user base
///    most titles sit at one or two votes, so "5.0 (1)" on a card reads as
///    broken or faked, and it anchors everyone who rates after it. The
///    threshold in [shouldShowAverage] is the only thing keeping a single vote
///    off the screen, and an off-by-one there (`>` instead of `>=`) still looks
///    perfectly reasonable in a list full of popular titles.
///
/// 2. A vote the user never cast. [validateScore] deliberately rejects instead
///    of clamping: a 0 from a widget meaning "no selection", a 6 from an
///    off-by-one star index, or a 7 from a hand-edited DB row must resolve to
///    "nothing happened", not to a silent 1- or 5-star vote that is
///    indistinguishable from a real one and can only be undone by re-rating.
///    It also has to stay tolerant of the wire format, where the same score
///    arrives as `4`, `4.0` and `"4"` depending on how PHP encoded it.
void main() {
  group('shouldShowAverage', () {
    test('a single vote is not an average', () {
      expect(shouldShowAverage(1), isFalse,
          reason: 'one voter shown as a bold 5.0 reads as a bug, and anchors '
              'everyone who rates that title afterwards');
    });

    test('two votes are still below the threshold', () {
      expect(shouldShowAverage(2), isFalse);
    });

    test('exactly the threshold shows', () {
      expect(shouldShowAverage(3), isTrue,
          reason: 'the threshold is inclusive; a `>` here would silently cost '
              'every 3-vote title its number');
    });

    test('above the threshold shows', () {
      expect(shouldShowAverage(4), isTrue);
      expect(shouldShowAverage(4212), isTrue);
    });

    test('no votes at all does not show', () {
      expect(shouldShowAverage(0), isFalse);
    });

    test('a negative count cannot show an average', () {
      expect(shouldShowAverage(-1), isFalse,
          reason: 'a COUNT() can never be negative, but the field is parsed '
              'from untrusted JSON, so the guard must hold anyway');
    });
  });

  group('ratingLabel', () {
    test('never rated invites the first vote', () {
      expect(
        ratingLabel(const RatingSummary(average: 0, count: 0)),
        'Be the first to rate',
      );
    });

    test('the empty summary — every failure path — is treated as never rated',
        () {
      expect(
        ratingLabel(const RatingSummary.empty()),
        'Be the first to rate',
        reason: 'a network failure resolves to empty, so this string is what '
            'the user sees when the server is unreachable',
      );
    });

    test('below the threshold shows the count but never the average', () {
      // The average is withheld because one person's 5.0 would anchor everyone
      // who reads it. The COUNT is not an anchor, and hiding it too left the
      // page unable to answer "did my vote land?" — the one question a rater
      // actually has.
      expect(
        ratingLabel(const RatingSummary(average: 5, count: 1)),
        'Rate this · 1 rating',
        reason: 'the provisional 5.0 must not reach the string at all — a '
            'label is as public as a card',
      );
      expect(
        ratingLabel(const RatingSummary(average: 1, count: 2)),
        'Rate this · 2 ratings',
      );
    });

    test('the withheld average never appears in the below-threshold label', () {
      for (var count = 1; count < 3; count++) {
        final label = ratingLabel(RatingSummary(average: 4.7, count: count));
        expect(label.contains('4.7'), isFalse,
            reason: 'count $count is below the threshold, so the average must '
                'not be recoverable from the string');
      }
    });

    test('exactly at the threshold shows the score', () {
      expect(
        ratingLabel(const RatingSummary(average: 4.25, count: 3)),
        '4.3 (3)',
        reason: 'the boundary flips the branch, and toStringAsFixed rounds',
      );
    });

    test('a whole average still shows one decimal', () {
      expect(
        ratingLabel(const RatingSummary(average: 4, count: 12)),
        '4.0 (12)',
        reason: 'PHP sends a whole average as `4`; "4 (12)" next to "4.3 (9)" '
            'looks like two different widgets',
      );
    });

    test('a nonzero average with a zero count is still never rated', () {
      expect(
        ratingLabel(const RatingSummary(average: 4.8, count: 0)),
        'Be the first to rate',
        reason: 'count is the authority, not average — a stale average with no '
            'rows behind it must not be presented as a score',
      );
    });
  });

  group('validateScore', () {
    test('accepts every score in range', () {
      expect(validateScore(1), 1);
      expect(validateScore(3), 3);
      expect(validateScore(5), 5);
    });

    test('rejects 0, the "no selection" value', () {
      expect(validateScore(0), isNull,
          reason: 'a star widget hands over 0 for "nothing tapped"; clamping '
              'would file that as a 1-star vote the user never cast');
    });

    test('rejects 6, one past the last star', () {
      expect(validateScore(6), isNull,
          reason: 'an off-by-one star index must fail visibly, not become a '
              '5-star vote');
    });

    test('rejects a negative score', () {
      expect(validateScore(-1), isNull);
    });

    test('rejects a fractional score', () {
      expect(validateScore(2.5), isNull,
          reason: 'a half-star means a UI that believes in half-stars; '
              'rounding it would invent the user intent');
    });

    test('accepts an integral double, which is how JSON sends a whole number',
        () {
      expect(validateScore(4.0), 4,
          reason: 'json_decode turns `4` into 4.0 often enough that rejecting '
              'it would drop real votes');
    });

    test('accepts a numeric string, which is how the server sends it', () {
      expect(validateScore('4'), 4);
    });

    test('trims a numeric string before parsing', () {
      expect(validateScore(' 3 '), 3);
    });

    test('rejects a non-numeric string', () {
      expect(validateScore('abc'), isNull);
    });

    test('rejects an empty string', () {
      expect(validateScore(''), isNull,
          reason: 'an absent server field arrives as "" as often as as null');
    });

    test('null — signed out, or never voted — is not a score', () {
      expect(validateScore(null), isNull);
    });

    test('rejects a bool', () {
      expect(validateScore(true), isNull,
          reason: 'bool is not a num in Dart, but any stringify path would '
              'make `true` parseable one day');
    });

    test('rejects NaN and infinity', () {
      expect(validateScore(double.nan), isNull);
      expect(validateScore(double.infinity), isNull,
          reason: 'toInt() on an infinite double throws, so this must be '
              'rejected before the range check');
    });

    test('rejects an out-of-range value that arrived as a string', () {
      expect(validateScore('7'), isNull,
          reason: 'the string path must run the same range check as the num '
              'path — this is the hand-edited-DB case');
    });
  });
}
