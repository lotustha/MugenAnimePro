import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';

import 'comment_ban.dart';
import 'storage_service_provider.dart';
import '../model/watch_party.dart';

/// Thrown by [WatchPartyService] on anything the caller should surface —
/// a validation rejection, a moderation state (banned/full/ended), a rate
/// limit, or a plain network failure. [message] is user-facing text.
class WatchPartyException implements Exception {
  final String message;

  /// Set when party.php refused because the account is banned from
  /// commenting (403 `code: comment_banned`); a ban covers party chat and
  /// party reports.
  final CommentBan? ban;
  WatchPartyException(this.message, {this.ban});

  @override
  String toString() => message;
}

/// Reads a `party_<id>` FCM nudge's target party id out of a data-only
/// message, or null when this payload is not a party nudge at all.
///
/// Both fields have to be present and `partyId` has to parse — a bare
/// `partyId` with no `kind` is treated as *not* a party message rather than
/// guessed at, since every real nudge the backend sends carries both.
int? partyIdFromNudge(Map<String, dynamic> data) {
  if (data['kind'] == null) return null;
  return int.tryParse('${data['partyId']}');
}

/// The client for `party.php` — create/list/join/leave/end a watch party,
/// its chat, its member poll, and host moderation (kick/ban/report).
///
/// Mirrors [CommentService] exactly: same `LocalStorageService.dio` (base
/// url from `serverConfig.hindiAnimeApi`, no custom timeouts), same
/// plain-uid auth (the signed-in Firebase uid sent as `uid` on every call —
/// the server checks it against `userTableHindi` itself), same
/// try/on-DioException error handling. The one thing this service does that
/// CommentService doesn't: it throws on failure rather than degrading to an
/// empty result, because a watch party's actions (join, kick, ban...) have
/// no sensible silent-failure fallback — the caller needs to know.
class WatchPartyService extends GetxService {
  final LocalStorageService _storage = Get.find<LocalStorageService>();

  Dio? get _dio => _storage.dio;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  /// Same rule as [CommentService._displayName]: never the email address —
  /// the server rejects anything containing '@' anyway, so a good local
  /// default avoids a round trip just to find that out.
  String get _displayName {
    return ownViewerName(FirebaseAuth.instance.currentUser?.displayName);
  }

  String? get _photoUrl {
    final value = FirebaseAuth.instance.currentUser?.photoURL?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  /// Every party action is uid-gated server-side (even `list`), so a signed
  /// out caller is rejected here rather than spending a round trip to learn
  /// the same thing from a 401.
  String _requireUid() {
    final uid = _uid;
    if (uid == null) throw WatchPartyException('Sign in to use watch parties.');
    return uid;
  }

  Dio _requireDio() {
    final client = _dio;
    if (client == null) throw WatchPartyException('Try again later.');
    return client;
  }

  /// Reads every open party the caller may join.
  Future<List<WatchParty>> listParties() async {
    final uid = _requireUid();
    // Private rooms come back only on request: this client badges them and
    // asks for the code on tap; older clients (public-only strip) don't
    // send the flag and keep getting the list they were built for.
    final data = await _get('list', {'uid': uid, 'includePrivate': '1'});
    final raw = data is Map ? data['parties'] : null;
    if (raw is! List) return const [];
    return raw
        .map((e) => e is Map<String, dynamic>
            ? WatchParty.fromJson(e)
            : e is Map
                ? WatchParty.fromJson(Map<String, dynamic>.from(e))
                : null)
        .whereType<WatchParty>()
        .toList();
  }

  Future<WatchParty> createParty({
    required String title,
    required String animeTitle,
    required String detailUrl,
    required String episodePath,
    required String posterUrl,
    required bool isPrivate,
  }) async {
    final uid = _requireUid();
    final data = await _post('create', {
      'uid': uid,
      'displayName': _displayName,
      'title': title,
      'animeTitle': animeTitle,
      'detailUrl': detailUrl,
      'episodePath': episodePath,
      'posterUrl': posterUrl,
      'visibility': isPrivate ? 'private' : 'public',
      if (_photoUrl != null) 'photoUrl': _photoUrl,
    });
    return _party(data);
  }

  Future<WatchParty> joinParty(int id) async {
    final uid = _requireUid();
    final data = await _post('join', {
      'uid': uid,
      'displayName': _displayName,
      'partyId': id,
      if (_photoUrl != null) 'photoUrl': _photoUrl,
    });
    return _party(data);
  }

  Future<WatchParty> joinByCode(String code) async {
    final uid = _requireUid();
    final data = await _post('joinByCode', {
      'uid': uid,
      'displayName': _displayName,
      'inviteCode': code,
      if (_photoUrl != null) 'photoUrl': _photoUrl,
    });
    return _party(data);
  }

  Future<void> leaveParty(int id) async {
    final uid = _requireUid();
    await _post('leave', {'uid': uid, 'partyId': id});
  }

  Future<void> endParty(int id) async {
    final uid = _requireUid();
    await _post('end', {'uid': uid, 'partyId': id});
  }

  Future<void> sendMessage(int id, String body) async {
    final uid = _requireUid();
    await _post('message', {'uid': uid, 'partyId': id, 'body': body});
  }

  /// [paused], [episodePath], [animeTitle], [detailUrl] and [posterUrl] are
  /// host-only: the server ignores them from members, and an episode change
  /// from a non-VIP host comes back as a 403 (`Go VIP ...`).
  Future<PartyPollResponse> poll(
    int id, {
    required int afterId,
    int? playheadSeconds,
    bool? paused,
    String? episodePath,
    String? animeTitle,
    String? detailUrl,
    String? posterUrl,
  }) async {
    final uid = _requireUid();
    final data = await _get('poll', {
      'uid': uid,
      'partyId': id,
      'afterId': afterId,
      if (playheadSeconds != null) 'playheadSeconds': playheadSeconds,
      if (paused != null) 'paused': paused ? '1' : '0',
      if (episodePath != null && episodePath.isNotEmpty)
        'episodePath': episodePath,
      if (animeTitle != null && animeTitle.isNotEmpty) 'animeTitle': animeTitle,
      if (detailUrl != null && detailUrl.isNotEmpty) 'detailUrl': detailUrl,
      if (posterUrl != null && posterUrl.isNotEmpty) 'posterUrl': posterUrl,
    });
    if (data is! Map) throw WatchPartyException('Unexpected response.');
    return PartyPollResponse.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> kick(int id, String uid) async {
    final callerUid = _requireUid();
    await _post('kick', {'uid': callerUid, 'partyId': id, 'targetUid': uid});
  }

  Future<void> ban(int id, String uid) async {
    final callerUid = _requireUid();
    await _post('ban', {'uid': callerUid, 'partyId': id, 'targetUid': uid});
  }

  Future<void> report(int id, {int? messageId, String? uid}) async {
    final callerUid = _requireUid();
    await _post('report', {
      'uid': callerUid,
      'partyId': id,
      if (messageId != null) 'messageId': messageId,
      if (uid != null) 'reportedUid': uid,
    });
  }

  // ── transport ─────────────────────────────────────────────────────────

  WatchParty _party(Object? data) {
    if (data is Map<String, dynamic>) return WatchParty.fromJson(data);
    if (data is Map)
      return WatchParty.fromJson(Map<String, dynamic>.from(data));
    throw WatchPartyException('Unexpected response.');
  }

  Future<Object?> _get(String action, Map<String, Object?> query) async {
    final client = _requireDio();
    try {
      final response = await client
          .get('/party.php', queryParameters: {'action': action, ...query});
      return response.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Object?> _post(String action, Map<String, Object?> body) async {
    final client = _requireDio();
    try {
      final response = await client.post('/party.php',
          queryParameters: {'action': action}, data: body);
      return response.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  /// Maps a failed call to user-facing text.
  ///
  /// Locked handling rule: production nginx (aaPanel) serves a static HTML
  /// page for any upstream 404, regardless of what `party.php` actually
  /// sent — so a 404 body is never JSON and must never be parsed for an
  /// `error` message. Every other status `party.php` returns (400/401/403/
  /// 409/410/429...) carries a real `{"error": "..."}` body, whose text is
  /// surfaced as-is — including 429's, which is already the literal string
  /// `'slow down'` from the server.
  WatchPartyException _mapError(DioException e) {
    final status = e.response?.statusCode;
    if (status == 404) return WatchPartyException('Not found');
    final data = e.response?.data;
    if (data is Map && data['error'] != null) {
      return WatchPartyException('${data['error']}',
          ban: CommentBan.fromErrorBody(data));
    }
    return WatchPartyException('Something went wrong. Try again.');
  }
}
