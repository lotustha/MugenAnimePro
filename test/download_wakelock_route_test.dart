import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

/// The download queue releases the wakelock when it drains -- unless a video
/// is playing. The party page plays video exactly like the watch page and
/// must be treated the same, or a member's screen sleeps mid-episode the
/// moment a background download finishes.
void main() {
  test('playback routes keep the wakelock', () {
    expect(routeHoldsPlaybackWakelock(Routes.WATCH_ANIME), isTrue);
    expect(routeHoldsPlaybackWakelock(Routes.PARTY_ROOM), isTrue);
    expect(routeHoldsPlaybackWakelock(Routes.OFFLINE_PLAYER), isTrue);
    expect(routeHoldsPlaybackWakelock('${Routes.PARTY_ROOM}?x=1'), isTrue);
  });

  test('non-playback routes release it', () {
    expect(routeHoldsPlaybackWakelock(Routes.HOME_SCREEN), isFalse);
    expect(routeHoldsPlaybackWakelock(Routes.DOWNLOADS), isFalse);
    expect(routeHoldsPlaybackWakelock(''), isFalse);
  });
}
