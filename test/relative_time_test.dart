import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/relative_time.dart';

void main() {
  group('relativeTimeLabel', () {
    test('the database-measured age wins over both string forms', () {
      // The strings can be read in the wrong timezone and be hours out without
      // anything failing loudly; ageSeconds carries no timezone at all.
      expect(
        relativeTimeLabel(
          ageSeconds: 60 * 60 * 24 * 4,
          iso: '1999-01-01T00:00:00Z',
          mysql: '1999-01-01 00:00:00',
        ),
        '4 days ago',
      );
    });

    test('a fresh comment reads as just posted', () {
      expect(relativeTimeLabel(ageSeconds: 0), 'a moment ago');
    });

    test('a negative age falls through rather than reading as the future', () {
      // A device clock behind the server's would otherwise render "in an hour".
      expect(relativeTimeLabel(ageSeconds: -3600), isNull);
      expect(
        relativeTimeLabel(ageSeconds: -3600, iso: '1999-01-01T00:00:00Z'),
        isNotNull,
      );
    });

    test('a moment ago reads as such', () {
      final iso = DateTime.now()
          .toUtc()
          .subtract(const Duration(seconds: 5))
          .toIso8601String();
      expect(relativeTimeLabel(iso: iso), 'a moment ago');
    });

    test('days are counted from the instant, not the wall clock', () {
      final iso =
          DateTime.now().toUtc().subtract(const Duration(days: 4)).toIso8601String();
      expect(relativeTimeLabel(iso: iso), '4 days ago');
    });

    test('a server clock a few seconds ahead does not read as the future', () {
      // "in a moment" beside a comment that plainly already exists reads as a
      // bug, and a device clock slightly ahead of the server is ordinary.
      final iso =
          DateTime.now().toUtc().add(const Duration(seconds: 20)).toIso8601String();
      expect(relativeTimeLabel(iso: iso), 'just now');
    });

    test('falls back to the bare DATETIME, read as UTC', () {
      // The old field carries no zone. Parsed as device-local it would land
      // hours out for anyone east of the VPS, so the fallback forces UTC.
      final mysql = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 2))
          .toString()
          .split('.')
          .first;
      expect(relativeTimeLabel(mysql: mysql), '2 days ago');
    });

    test('the instant wins when both are present', () {
      final iso =
          DateTime.now().toUtc().subtract(const Duration(minutes: 3)).toIso8601String();
      expect(relativeTimeLabel(iso: iso, mysql: '1999-01-01 00:00:00'),
          '3 minutes ago');
    });

    test('nothing legible means no age at all', () {
      // Inventing "just now" for a comment of unknown age is worse than the
      // blank the caller renders instead.
      expect(relativeTimeLabel(), isNull);
      expect(relativeTimeLabel(iso: '', mysql: '   '), isNull);
      expect(relativeTimeLabel(iso: 'not a date'), isNull);
    });
  });

  group('formatPlaybackPosition', () {
    test('minutes and seconds under an hour', () {
      expect(formatPlaybackPosition(0), '0:00');
      expect(formatPlaybackPosition(9), '0:09');
      expect(formatPlaybackPosition(724), '12:04');
      expect(formatPlaybackPosition(3599), '59:59');
    });

    test('hours appear only once there are any', () {
      expect(formatPlaybackPosition(3600), '1:00:00');
      expect(formatPlaybackPosition(3753), '1:02:33');
    });

    test('a negative position is clamped rather than rendered', () {
      expect(formatPlaybackPosition(-5), '0:00');
    });
  });
}
