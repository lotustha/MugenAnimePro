import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/ad_free_window.dart';

void main() {
  final now = DateTime(2026, 9, 14, 12, 0, 0);

  group('adFreeWindowActive', () {
    test('inside the window', () {
      expect(adFreeWindowActive(now.add(const Duration(minutes: 1)), now),
          isTrue);
    });

    test('nothing stored means no window', () {
      expect(adFreeWindowActive(null, now), isFalse);
    });

    test('the exact expiry instant is over, not still running', () {
      // Otherwise the last millisecond is ambiguous and the countdown can show
      // 00:00 while the gate still lets an episode through.
      expect(adFreeWindowActive(now, now), isFalse);
      expect(adFreeWindowActive(now.subtract(const Duration(seconds: 1)), now),
          isFalse);
    });
  });

  group('grantedWindowEnd', () {
    test('45 minutes from the grant', () {
      expect(grantedWindowEnd(now), now.add(const Duration(minutes: 45)));
      expect(kAdFreeWindow, const Duration(minutes: 45));
    });
  });

  group('adFreeRemaining', () {
    test('counts down, and never goes negative', () {
      expect(adFreeRemaining(now.add(const Duration(minutes: 10)), now),
          const Duration(minutes: 10));
      expect(adFreeRemaining(now.subtract(const Duration(minutes: 10)), now),
          Duration.zero);
      expect(adFreeRemaining(null, now), Duration.zero);
    });
  });

  group('sanitizedWindowEnd', () {
    test('a normal stored window is kept', () {
      final end = now.add(const Duration(minutes: 20));
      expect(sanitizedWindowEnd(end, now), end);
    });

    test('an expiry further out than one window is not one we granted', () {
      // A device clock that jumped backwards, or a hand-edited storage file,
      // must not buy a year of ad-free.
      expect(sanitizedWindowEnd(now.add(const Duration(days: 365)), now),
          isNull);
      expect(sanitizedWindowEnd(now.add(const Duration(minutes: 46)), now),
          isNull);
    });

    test('an already-expired window passes through and simply reads inactive',
        () {
      final past = now.subtract(const Duration(minutes: 5));
      expect(sanitizedWindowEnd(past, now), past);
      expect(adFreeWindowActive(sanitizedWindowEnd(past, now), now), isFalse);
    });
  });

  group('formatAdFreeRemaining', () {
    test('mm:ss, zero padded', () {
      expect(formatAdFreeRemaining(const Duration(minutes: 42, seconds: 10)),
          '42:10');
      expect(formatAdFreeRemaining(const Duration(seconds: 9)), '00:09');
      expect(formatAdFreeRemaining(Duration.zero), '00:00');
    });

    test('a full window is under an hour, so no hours field', () {
      expect(formatAdFreeRemaining(kAdFreeWindow), '45:00');
    });
  });
}
