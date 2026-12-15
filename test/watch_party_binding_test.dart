import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/watch-party/bindings/watch_party_binding.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';

/// `WatchAnimeController.attachParty` (host starts a party from the episode
/// on screen) replaces the room controller with one carrying the new party's
/// id: `Get.delete` then `Get.put`. GetX keeps a `fenix` registration's lazy
/// builder alive across `delete`, and `put` is a silent no-op while a key
/// exists -- so with fenix the override was dropped and the rebuilt default
/// controller polled `partyId=0` (every host saw "Reconnecting", 2026-09-01).
/// The binding must therefore register the controller WITHOUT fenix, so a
/// delete really frees the key for the put.
void main() {
  setUp(Get.reset);

  test('deleting the room controller registration frees the key', () {
    WatchPartyBinding().dependencies();
    expect(Get.isRegistered<WatchPartyController>(), isTrue);

    Get.delete<WatchPartyController>(force: true);

    expect(Get.isRegistered<WatchPartyController>(), isFalse,
        reason: 'a fenix registration would survive delete and swallow the '
            'override instance attachParty puts next');
  });
}
