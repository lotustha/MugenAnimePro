import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/server_config.dart';

/// One target's rating state as the server sees it.
///
/// [myScore] is null both when nobody is signed in and when the signed-in user
/// has not voted — the UI treats those the same (an empty star row), so they
/// are deliberately not distinguished here.
class RatingSummary {
  final double average;
  final int count;
  final int? myScore;

  const RatingSummary({
    required this.average,
    required this.count,
    this.myScore,
  });

  /// What every failure path and every never-rated target resolves to. Const so
  /// it costs nothing to hand out from a list builder.
  const RatingSummary.empty()
      : average = 0,
        count = 0,
        myScore = null;

  /// Tolerant on purpose: PHP's json_encode emits `4` for a whole average and
  /// `"12"` for a COUNT() that came back as a string binding, so neither field
  /// can be cast straight to its Dart type.
  factory RatingSummary.fromJson(Map<String, dynamic> json) {
    final rawAvg = json['average'];
    final rawCount = json['count'];
    return RatingSummary(
      average: rawAvg is num
          ? rawAvg.toDouble()
          : double.tryParse('${rawAvg ?? ''}') ?? 0,
      count: rawCount is num
          ? rawCount.toInt()
          : int.tryParse('${rawCount ?? ''}') ?? 0,
      // Reuses the request-side validator so a corrupt row (score 0, or 7 from
      // a hand-edited DB) can never light up a star that does not exist.
      myScore: validateScore(json['myScore']),
    );
  }

  Map<String, dynamic> toJson() => {
        'average': average,
        'count': count,
        'myScore': myScore,
      };
}

/// Below this many votes the average is hidden rather than shown.
const int kMinRatingsToShowAverage = 3;

/// Whether an average is worth putting on screen at all.
///
/// WHY a threshold instead of always showing the number: the user base is small
/// enough that most titles sit at one or two votes, and a bold "5.0 (1 rating)"
/// reads as broken — either a bug or a fake — which costs trust across the whole
/// list, not just that card. Worse, the first number shown becomes the anchor:
/// everyone who sees a lone 5.0 rates relative to it, so one stray vote steers
/// that title's score permanently. Three votes is where the average stops being
/// one person's opinion wearing an average's clothes.
///
/// Free of plugin state so it is directly testable.
bool shouldShowAverage(int count) => count >= kMinRatingsToShowAverage;

/// The one line of copy shown next to the stars.
///
/// Each branch is a different ask: a rated title shows the score, an unrated one
/// invites the first vote, and a title under the threshold invites a vote
/// without leaking the provisional average (see [shouldShowAverage]).
///
/// Free of plugin state so it is directly testable.
String ratingLabel(RatingSummary s) {
  if (s.count <= 0) return 'Be the first to rate';
  // Below the threshold the AVERAGE is withheld -- one person's 5.0 would
  // anchor everyone who read it. The COUNT is not an anchor, and withholding it
  // as well left the page unable to answer the one question a rater actually
  // has: did my vote land, and is anyone else here?
  if (!shouldShowAverage(s.count)) {
    return s.count == 1
        ? 'Rate this · 1 rating'
        : 'Rate this · ${s.count} ratings';
  }
  return '${s.average.toStringAsFixed(1)} (${s.count})';
}

/// Normalizes anything that claims to be a score into 1..5, or null.
///
/// Never clamps. Clamping would turn a bug — an off-by-one star index, a widget
/// handing over 0 for "no selection", a server field that drifted — into a
/// silent 1-star or 5-star vote the user never cast and can only undo by
/// re-rating. A rejected score surfaces as "nothing happened", which is
/// recoverable and visible; a clamped one is indistinguishable from a real vote.
///
/// Strings are accepted because the same value arrives as `"4"` from JSON and
/// as `4` from a tap handler. Integral doubles are accepted for the same reason
/// (a JSON `4.0` is a valid 4); fractional ones are not — a 4.5 means a UI that
/// thinks half-stars exist, and rounding it would invent the user's intent.
///
/// Free of plugin state so it is directly testable.
int? validateScore(Object? raw) {
  if (raw == null) return null;
  // bool is not a num in Dart, but be explicit: `true` must never reach
  // num.tryParse via some future stringify path and become a vote.
  if (raw is bool) return null;

  final num? value = raw is num ? raw : num.tryParse(raw.toString().trim());
  if (value == null) return null;
  if (value is double && (value.isNaN || value.isInfinite)) return null;
  if (value != value.roundToDouble()) return null; // 4.5 and friends

  final score = value.toInt();
  if (score < 1 || score > 5) return null;
  return score;
}

/// Star ratings for anime and episodes.
///
/// Ratings are decoration: nothing in the app gates on them, so every call here
/// is best-effort and returns something renderable instead of throwing. A star
/// row that quietly stays empty is a far cheaper failure than an exception
/// crossing into a list builder.
class RatingService extends GetxService {
  final _storage = GetStorage();
  ServerConfig? _serverConfig;
  Dio? _dio;

  /// Server cap on `/ratings/bulk`. Requests are split to match it rather than
  /// truncated, so a 200-episode season still resolves completely.
  static const int _maxBulkIds = 100;

  /// Keyed "type:id". Survives navigation because the service outlives routes,
  /// so reopening a detail page paints the stars on the first frame instead of
  /// flashing an empty row while the network answers.
  ///
  /// Deliberately not persisted and never expired: an average that is minutes
  /// stale is invisible to the user, and the cost of being wrong is a tenth of
  /// a star.
  final Map<String, RatingSummary> _cache = {};

  String _key(String targetType, String targetId) => '$targetType:$targetId';

  /// Resolved lazily, mirroring LocalStorageService: the Firestore config can
  /// fail or arrive late on a slow connection, and a `late` field would make
  /// every later call throw LateInitializationError for the rest of the session.
  ServerConfig? get _config {
    if (_serverConfig != null) return _serverConfig;
    final raw = _storage.read('serverConfig');
    if (raw == null) return null;
    return _serverConfig =
        ServerConfig.fromJson(Map<String, dynamic>.from(raw));
  }

  /// `null` until the server config is available — callers fall back to cache
  /// instead of building a Dio on an empty baseUrl, which resolves against the
  /// device filesystem and fails in a much more confusing way.
  Dio? get dio {
    final config = _config;
    if (config == null || config.hindiAnimeApi.isEmpty) return null;
    return _dio ??= apiDio(BaseOptions(
      baseUrl: config.hindiAnimeApi,
      // Tighter than the app default on purpose: a stalled ratings call must
      // not hold a star row in its loading state on top of content the user can
      // already read.
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
    ));
  }

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  /// dio hands back a decoded Map for `application/json` but a raw String when
  /// the backend answers `text/html` — which index.php does whenever a PHP
  /// warning is printed before the JSON header. Returns null on anything else.
  Map<String, dynamic>? _asMap(dynamic data) {
    try {
      final decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (e) {
      debugPrint('[ratings] unparseable response: $e');
    }
    return null;
  }

  /// This user's own score for a target, if it is already in the cache.
  ///
  /// Deliberately cache-only and synchronous: the recommendation profile reads
  /// this once per favourite, and going to the network per title would turn
  /// building one shelf into dozens of requests. An absent score simply means
  /// the favourite is weighted as unrated.
  int? cachedMyScore({required String targetType, required String targetId}) =>
      _cache[_key(targetType, targetId)]?.myScore;

  /// The cached value for a target, or [RatingSummary.empty] — what every read
  /// failure resolves to.
  RatingSummary _fallback(String targetType, String targetId) =>
      _cache[_key(targetType, targetId)] ?? const RatingSummary.empty();

  /// One target's summary. Never throws.
  ///
  /// A cache hit short-circuits the request entirely: the average only moves
  /// when this device votes (which writes through in [rate]) or when strangers
  /// do, and neither is worth a request on every page open. Use [invalidate]
  /// when a caller genuinely needs fresh numbers.
  Future<RatingSummary> summaryFor({
    required String targetType,
    required String targetId,
  }) async {
    final key = _key(targetType, targetId);
    final cached = _cache[key];
    if (cached != null) return cached;

    final client = dio;
    if (client == null) return const RatingSummary.empty();

    try {
      final uid = _uid;
      final response = await client.get('/ratings', queryParameters: {
        'targetType': targetType,
        'targetId': targetId,
        // Omitted rather than sent empty when signed out: the server keys off
        // uid presence, and "" would read as a real account that never rated.
        if (uid != null) 'uid': uid,
      });
      final json = _asMap(response.data);
      if (json == null || json['status'] != 'success') {
        return _fallback(targetType, targetId);
      }
      // A target nobody has rated is a success with count 0, not an error, so
      // it gets cached like any other answer.
      final summary = RatingSummary.fromJson(json);
      _cache[key] = summary;
      return summary;
    } catch (e) {
      debugPrint('[ratings] summary failed for $key: $e');
      return _fallback(targetType, targetId);
    }
  }

  /// Summaries for many targets at once. Never throws.
  ///
  /// Exists because an episode list needs dozens of summaries to paint a single
  /// screen, and one request per row would out-cost the whole feature. Ids with
  /// no rows come back absent; callers should read a missing key as
  /// [RatingSummary.empty] rather than as an error.
  Future<Map<String, RatingSummary>> bulkFor({
    required String targetType,
    required List<String> ids,
  }) async {
    // Duplicates are routine when a list re-renders mid-scroll; deduping keeps
    // the id budget honest and the chunk count minimal.
    final unique = ids.where((id) => id.isNotEmpty).toSet().toList();
    if (unique.isEmpty) return {};

    final client = dio;
    if (client == null) return _cachedSubset(targetType, unique);

    final result = <String, RatingSummary>{};
    final uid = _uid;

    // Chunked, not truncated: a long season has to resolve completely or the
    // tail of the list would permanently render without stars.
    for (var start = 0; start < unique.length; start += _maxBulkIds) {
      final end = start + _maxBulkIds > unique.length
          ? unique.length
          : start + _maxBulkIds;
      final chunk = unique.sublist(start, end);
      try {
        final response = await client.get('/ratings/bulk', queryParameters: {
          'targetType': targetType,
          if (uid != null) 'uid': uid,
          // Joined into one value, and the server splits on ',' OR '%2C'.
          // dio runs every query value through Uri.encodeQueryComponent, whose
          // unreserved set excludes ',' -- so this separator arrives encoded.
          // A server splitting on a raw comma saw one giant id and answered
          // {} with HTTP 200: empty stars everywhere, no error, and single-id
          // calls still worked so it survived casual testing.
          'ids': chunk.join(','),
        });
        final json = _asMap(response.data);
        if (json == null || json['status'] != 'success') continue;
        final ratings = json['ratings'];
        if (ratings is! Map) continue;
        ratings.forEach((id, value) {
          if (value is! Map) return;
          final summary =
              RatingSummary.fromJson(Map<String, dynamic>.from(value));
          result['$id'] = summary;
          _cache[_key(targetType, '$id')] = summary;
        });
      } catch (e) {
        // One dead chunk must not cost the chunks that did answer, so this
        // continues instead of returning; its ids fall through to the cache
        // merge below.
        debugPrint('[ratings] bulk chunk failed ($targetType): $e');
      }
    }

    // Anything the network did not answer for is served from cache, so a
    // partial failure degrades to "slightly stale" instead of "stars vanished".
    for (final entry in _cachedSubset(targetType, unique).entries) {
      result.putIfAbsent(entry.key, () => entry.value);
    }
    return result;
  }

  Map<String, RatingSummary> _cachedSubset(
      String targetType, List<String> ids) {
    final out = <String, RatingSummary>{};
    for (final id in ids) {
      final cached = _cache[_key(targetType, id)];
      if (cached != null) out[id] = cached;
    }
    return out;
  }

  /// Casts or moves this user's vote. Returns the fresh summary, or null.
  ///
  /// Null means "no vote was recorded" — signed out, an invalid score, no server
  /// config yet, or the request failed. Unlike the read paths this deliberately
  /// does NOT fall back to the cached summary: handing back a plausible summary
  /// after a failed write would render as a filled star the server never stored,
  /// and the user would have no reason to try again.
  ///
  /// Re-rating is an UPSERT server-side (one row per uid+target), so calling
  /// this repeatedly moves the vote rather than stacking votes.
  Future<RatingSummary?> rate({
    required String targetType,
    required String targetId,
    required int score,
  }) async {
    final uid = _uid;
    if (uid == null) return null;

    // Validated here as well as on the server: a server rejection is
    // indistinguishable from a network failure at this call site, and this way
    // an impossible score never leaves the device in the first place.
    final valid = validateScore(score);
    if (valid == null) {
      debugPrint('[ratings] refusing out-of-range score: $score');
      return null;
    }

    final client = dio;
    if (client == null) return null;

    try {
      final response = await client.post('/user/rate', data: {
        'uid': uid,
        'targetType': targetType,
        'targetId': targetId,
        'score': valid,
      });
      final json = _asMap(response.data);
      if (json == null || json['status'] != 'success') {
        debugPrint('[ratings] rate rejected: ${json?['message']}');
        return null;
      }
      final summary = RatingSummary.fromJson(json);
      // Write-through, so the page the user just voted on shows their own star
      // immediately and the next open does not refetch what we already know.
      _cache[_key(targetType, targetId)] = summary;
      return summary;
    } catch (e) {
      debugPrint('[ratings] rate failed for $targetType:$targetId: $e');
      return null;
    }
  }

  /// Forces the next [summaryFor] for one target to hit the network.
  void invalidate({required String targetType, required String targetId}) {
    _cache.remove(_key(targetType, targetId));
  }

  /// Drops every cached summary. Belongs on sign-out: `myScore` is a property
  /// of the account, not the device, so the previous user's stars must not
  /// survive into the next user's session.
  void clearCache() => _cache.clear();
}
