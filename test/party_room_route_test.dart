import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/bindings/watch_anime_binding.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

/// Members of a watch party land on their own route (`PARTY_ROOM`), hosts
/// stay on the watch page. The route resolves to `PartyRoomView` (see
/// party_room_view_test.dart) but must keep the watch-anime BINDING, so
/// `openWatchParty`'s argument shape keeps working for members and
/// `WatchAnimeController` (player, servers, follow target) is reused
/// unchanged.
void main() {
  test('PARTY_ROOM is /party-room', () {
    expect(Routes.PARTY_ROOM, '/party-room');
  });

  test('PARTY_ROOM is registered with the watch-anime binding', () {
    final page = AppPages.routes.where((p) => p.name == Routes.PARTY_ROOM);
    expect(page, hasLength(1),
        reason: 'exactly one GetPage must be registered for /party-room');
    expect(page.single.binding, isA<WatchAnimeBinding>());
  });
}
