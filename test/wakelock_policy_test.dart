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

  // A rewarded ad takes the wakelock for itself and gives it up when it
  // closes. The unlock ad is shown over the watch page.
  group('shouldReleaseWakelockAfterAd', () {
    test('releases when no player page is open', () {
      expect(shouldReleaseWakelockAfterAd(playerOpen: false), isTrue);
    });

    test('leaves it on for a player page that is open', () {
      expect(shouldReleaseWakelockAfterAd(playerOpen: true), isFalse);
    });
  });
}
