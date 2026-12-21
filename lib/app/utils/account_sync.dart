import 'dart:convert';

/// What a `GET /user?uid=` reply says about the account.
enum AccountReadOutcome {
  /// The row was read: `{"success":true,"data":{...}}`.
  found,

  /// The server says there is no row for this uid, in exactly the words
  /// [kUserNotFoundMessage]. Only this may create the row.
  missing,

  /// Anything else: an error page, a JSON error, a body cut off, a row with
  /// no data. Nothing is known about the account, so nothing may be sent to
  /// it; the read is tried again.
  failed,
}

/// The server's answer for a uid with no row (`getUserDetails` in
/// index.php): `{"success":false,"message":"User not found"}`.
const String kUserNotFoundMessage = 'User not found';

/// The reply's JSON object, whether dio decoded it or handed back text (a
/// PHP notice or a wrong content type makes it text). Null when it is not a
/// JSON object at all.
Map<dynamic, dynamic>? _replyObject(Object? body) {
  Object? decoded = body;
  if (body is String) {
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      return null;
    }
  }
  return decoded is Map ? decoded : null;
}

/// Reads a `/user?uid=` reply. Pure, so each kind of reply is unit-tested.
AccountReadOutcome classifyAccountRead(Object? body) {
  final reply = _replyObject(body);
  if (reply == null) return AccountReadOutcome.failed;
  final success = reply['success'];
  if (success == true) {
    return reply['data'] is Map
        ? AccountReadOutcome.found
        : AccountReadOutcome.failed;
  }
  if (success == false && reply['message'] == kUserNotFoundMessage) {
    return AccountReadOutcome.missing;
  }
  return AccountReadOutcome.failed;
}

/// The account row of a [AccountReadOutcome.found] reply, else null.
Map<dynamic, dynamic>? accountRowOf(Object? body) {
  if (classifyAccountRead(body) != AccountReadOutcome.found) return null;
  return _replyObject(body)!['data'] as Map;
}

/// The three lists of an account row, decoded.
class AccountLists {
  const AccountLists(this.favourites, this.history, this.subscriptions);

  /// Anime entries (JSON objects).
  final List<Map<dynamic, dynamic>> favourites;
  final List<Map<dynamic, dynamic>> history;

  /// Alert titles.
  final List<String> subscriptions;
}

/// Decodes the row's favourites, history and alerts.
///
/// The backend stores each as a JSON string; an absent, null or empty field
/// is an empty list. Null when any of them cannot be read (cut off, not a
/// list, entries of the wrong kind): the caller must then neither adopt nor
/// send anything, because a push would replace the account's lists, which
/// are still there on the server, with the phone's.
AccountLists? parseAccountLists(Map<dynamic, dynamic> row) {
  List<dynamic>? listOf(Object? raw) {
    if (raw == null || raw == '') return const [];
    Object? decoded = raw;
    if (raw is String) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        return null;
      }
    }
    return decoded is List ? decoded : null;
  }

  final favourites = listOf(row['favoriteAnimeList']);
  final history = listOf(row['watchAnimeHistory']);
  final subscriptions = listOf(row['notificationSubscriptionList']);
  if (favourites == null || history == null || subscriptions == null) {
    return null;
  }
  if (!favourites.every((e) => e is Map) ||
      !history.every((e) => e is Map) ||
      !subscriptions.every((e) => e is String)) {
    return null;
  }
  return AccountLists(
    [for (final e in favourites) e as Map],
    [for (final e in history) e as Map],
    [for (final e in subscriptions) e as String],
  );
}
