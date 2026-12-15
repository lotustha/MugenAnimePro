import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/wakelock_policy.dart';

void main() {
  group('shouldReleaseWakelockOnPlayerClose', () {
    test('releases when no download is running', () {
      expect(
        shouldReleaseWakelockOnPlayerClose(downloadActive: false),
        isTrue,
      );
    });

    test('keeps the wakelock for an active download', () {
      expect(
        shouldReleaseWakelockOnPlayerClose(downloadActive: true),
        isFalse,
      );
    });
  });
}
