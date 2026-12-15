import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart' hide Response;
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

/// A `/manga/*` call the server refused or that never got an answer.
class MangaApiException implements Exception {
  /// HTTP status; 0 when no response arrived (timeout, offline).
  final int status;
  final String message;

  /// The server will not serve this title (adult, or unknown upstream).
  final bool unavailable;

  const MangaApiException(this.status, this.message,
      {this.unavailable = false});

  @override
  String toString() => 'MangaApiException($status, $message'
      '${unavailable ? ', unavailable' : ''})';
}

/// Suraj's own manga API (index.php → manga_scraper.php / manga_user.php),
/// reached through [ApiServiceProvider.dioExternalServer].
///
/// Catalogue calls throw [MangaApiException]. User-data calls (progress,
/// history, streak, readlist) are keyed by the Firebase uid: signed out they
/// make no request and answer null / false, and any failure is swallowed the
/// same way — reading progress is never worth an error.
class MangaApi extends GetxService {
  /// [dio] and [uid] are for tests; by default the shared external-server
  /// client and the signed-in Firebase user are used.
  MangaApi({Dio? dio, String? Function()? uid})
      : _injectedDio = dio,
        _uidOf = uid ?? _firebaseUid;

  final Dio? _injectedDio;
  final String? Function() _uidOf;

  static String? _firebaseUid() => FirebaseAuth.instance.currentUser?.uid;

  // Resolved per call: the provider rebuilds its client once the server
  // config lands.
  Dio get _dio =>
      _injectedDio ?? Get.find<ApiServiceProvider>().dioExternalServer;

  /// Statuses the server's readlist accepts, in menu order.
  static const readStatuses = [
    'reading',
    'plan_to_read',
    'completed',
    'on_hold',
    'dropped',
  ];

  // ---- transport ----------------------------------------------------------

  Future<dynamic> _get(String path, [Map<String, dynamic>? query]) =>
      _send(() => _dio.get(path,
          queryParameters: query, options: Options(validateStatus: (_) => true)));

  Future<dynamic> _post(String path, Map<String, dynamic> body) =>
      _send(() => _dio.post(path,
          data: body, options: Options(validateStatus: (_) => true)));

  Future<dynamic> _send(Future<Response> Function() request) async {
    final Response response;
    try {
      response = await request();
    } on DioException catch (e) {
      throw MangaApiException(
          e.response?.statusCode ?? 0, e.message ?? 'Network error');
    }
    return _data(response);
  }

  /// Unwraps `{success:true,data:...}`; anything else throws.
  dynamic _data(Response response) {
    final status = response.statusCode ?? 0;
    var body = response.data;
    if (body is String) {
      try {
        body = jsonDecode(body);
      } catch (_) {
        // An HTML error page from the proxy: falls through as a failure.
      }
    }
    if (body is Map && body['success'] == true) return body['data'];
    final message = body is Map ? body['message']?.toString() : null;
    throw MangaApiException(
      status,
      (message == null || message.isEmpty) ? 'Request failed ($status)' : message,
      unavailable: body is Map && body['unavailable'] == true,
    );
  }

  /// Runs [call] with the signed-in uid; null when signed out or on failure.
  Future<T?> _user<T>(Future<T> Function(String uid) call) async {
    final uid = _uidOf();
    if (uid == null || uid.isEmpty) return null;
    try {
      return await call(uid);
    } catch (_) {
      return null;
    }
  }

  /// A user-data mutation: true when the server accepted it.
  Future<bool> _userPost(String path, Map<String, dynamic> body) async =>
      await _user((uid) async {
        await _post(path, {'uid': uid, ...body});
        return true;
      }) ??
      false;

  // ---- catalogue ----------------------------------------------------------

  Future<MangaPage<MangaCard>> popularPage({int page = 1}) async =>
      MangaPage.cards(ImageHeaders.register(
          await _get('/manga/popular', {if (page > 1) 'page': page})));

  /// Trending + recently updated rows.
  Future<MangaHomeData> home() async =>
      MangaHomeData.fromJson(ImageHeaders.register(await _get('/manga/home')));

  /// Filtered search. Callers must check [MangaSearchQuery.isRunnable] first:
  /// an empty query with no filter is a 400.
  Future<MangaPage<MangaCard>> searchPage(MangaSearchQuery query,
          {int page = 1}) async =>
      MangaPage.cards(ImageHeaders.register(await _get('/manga/search', {
        ...query.toQuery(),
        if (page > 1) 'page': page,
      })));

  Future<List<String>> genres() async {
    final d = await _get('/manga/genres');
    final arr = d is Map ? d['genres'] : d;
    return arr is List
        ? arr.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
        : const [];
  }

  /// Throws [MangaApiException] with `unavailable` for a title the server
  /// will not serve.
  Future<MangaDetail> detail(String slug) async {
    final d = ImageHeaders.register(await _get('/manga/detail', {'slug': slug}));
    if (d is! Map) throw const MangaApiException(200, 'Malformed manga detail');
    return MangaDetail.fromJson(d);
  }

  /// Image URLs of one chapter, in reading order. [chapterId] is
  /// `<slug>/<chapter-slug>`; Dio encodes the slash in the query string.
  Future<List<String>> chapterPages(String chapterId) async {
    final d =
        ImageHeaders.register(await _get('/manga/chapter', {'id': chapterId}));
    dynamic arr = d;
    if (d is Map) arr = d['images'] ?? d['pages'];
    if (arr is List) {
      return arr
          .map((e) =>
              e is Map ? (e['url'] ?? e['image'] ?? '').toString() : e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  // ---- reading data (signed-in only; never throws) ------------------------

  /// Records the reader position. Null when signed out or the call failed.
  Future<MangaProgressResult?> saveProgress(MangaProgressUpdate u) =>
      _user((uid) async => MangaProgressResult.fromJson(
          await _post('/manga/progress', {'uid': uid, ...u.toJson()})));

  Future<List<MangaContinueEntry>?> continueReading({int limit = 20}) =>
      _user((uid) async => MangaContinueEntry.list(ImageHeaders.register(
          await _get('/manga/continue', {'uid': uid, 'limit': limit}))));

  /// One page of reading history (20 per page).
  Future<MangaPage<MangaContinueEntry>?> history({int page = 1}) =>
      _user((uid) async {
        final d = ImageHeaders.register(await _get(
            '/manga/history', {'uid': uid, if (page > 1) 'page': page}));
        final items = MangaContinueEntry.list(d);
        return MangaPage(items,
            hasNextPage: MangaPage.hasNextOf(d, items.length));
      });

  /// Forgets every progress row of one title.
  Future<bool> deleteHistory(String slug) =>
      _userPost('/manga/history/remove', {'slug': slug});

  /// Finished chapters + last position inside one title.
  Future<MangaReads?> reads(String slug) => _user((uid) async =>
      MangaReads.fromJson(
          await _get('/manga/reads', {'uid': uid, 'slug': slug})));

  Future<MangaStreak?> streak() => _user<MangaStreak?>((uid) async =>
      MangaStreak.fromJson(await _get('/manga/streak', {'uid': uid})));

  Future<List<ReadlistEntry>?> readlist() => _user((uid) async =>
      ReadlistEntry.list(ImageHeaders.register(
          await _get('/manga/readlist', {'uid': uid}))));

  /// Adds or moves a title on the readlist. [status] is one of
  /// [readStatuses]; [title]/[thumbnail] spare the server a detail lookup.
  Future<bool> setReadlistStatus(String slug, String status,
          {String? title, String? thumbnail}) =>
      _userPost('/manga/readlist', {
        'mangaId': slug,
        'status': status,
        if (title != null && title.isNotEmpty) 'title': title,
        if (thumbnail != null && thumbnail.isNotEmpty) 'thumbnail': thumbnail,
      });

  /// A null status is the server's "remove" (no DELETE verbs).
  Future<bool> removeFromReadlist(String slug) =>
      _userPost('/manga/readlist', {'mangaId': slug, 'status': null});

  /// 1–10, or null to clear. The title must already be on the readlist.
  Future<bool> setReadlistScore(String slug, int? score) {
    assert(score == null || (score >= 1 && score <= 10));
    return _userPost('/manga/readlist/score', {'mangaId': slug, 'score': score});
  }

  /// New-chapter pushes for one readlist title. Returns the server's
  /// resulting value, or null when signed out or the call failed.
  Future<bool?> setReadlistNotify(String slug, bool notify) =>
      _user((uid) async {
        final d = await _post('/manga/readlist/notify',
            {'uid': uid, 'mangaId': slug, 'notify': notify});
        return d is Map && d['notify'] is bool ? d['notify'] as bool : notify;
      });
}
