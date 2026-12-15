import 'package:get_storage/get_storage.dart';

/// GetStorage key for the viewer's local watch-party block list.
const String kPartyBlockedUidsKey = 'partyBlockedUids';

/// Parses whatever GetStorage handed back for [kPartyBlockedUidsKey] into a
/// set of blocked uids.
///
/// Pure so the parsing is testable without GetStorage in the loop. Storage
/// always round-trips a `List` through JSON, but a fresh install, a
/// manually-cleared box, or a legacy value of the wrong shape must all
/// degrade to "nobody blocked" rather than throw.
Set<String> partyBlockedUidsFrom(Object? stored) {
  if (stored is! List) return const <String>{};
  return stored.map((e) => '$e').where((s) => s.isNotEmpty).toSet();
}

/// The viewer's local "block for me" list for watch-party chat.
///
/// Deliberately device-only, unlike the comments feature's block: comments
/// send the viewer's uid on every read so the *server* can omit a blocked
/// author's rows (see `CommentService.list`/`.block`), and `party.php` has
/// no equivalent per-viewer block endpoint. So this is filtered client-side,
/// in the chat view's own message selector — the closest local mirror of
/// what the server does for comments.
class PartyBlockedUsers {
  static Set<String> read() =>
      partyBlockedUidsFrom(GetStorage().read(kPartyBlockedUidsKey));

  static void block(String uid) {
    if (uid.isEmpty) return;
    final updated = read()..add(uid);
    GetStorage().write(kPartyBlockedUidsKey, updated.toList());
  }
}
