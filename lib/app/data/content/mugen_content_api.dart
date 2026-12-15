import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/content/paged_feed.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/mugen_api_service.dart';

export 'package:suraj_anime/app/data/content/paged_feed.dart' show FeedPage;

/// The post is not there (HTTP 404): an unknown or retired slug.
class ContentNotFound implements Exception {
  @override
  String toString() => 'ContentNotFound';
}

/// News posts and wallpapers from MugenStream (all GET, no auth).
///
/// Its own small client rather than methods on `MugenApiService`, so tests
/// can hand it a [Dio] or replace it with a fake.
///
/// Both lists change shape when `page` is missing (a bare array), and a
/// non-numeric `limit` on the wallpaper list returns the whole catalogue, so
/// every list call sends `page` and a constant numeric `limit`.
///
/// There is deliberately no call for one wallpaper: reading
/// `/api/wallpapers/<id>` adds one to its download counter.
class MugenContentApi {
  MugenContentApi({Dio? dio})
      : _dio = dio ??
            apiDio(BaseOptions(
              baseUrl: MugenApiService.baseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
            ));

  final Dio _dio;

  /// The client's base URL and timeouts, so a test can pin the defaults.
  @visibleForTesting
  BaseOptions get options => _dio.options;

  static const postsPageSize = 20;
  static const wallpapersPageSize = 36;

  /// `GET /api/posts?limit=20&page=<page>`, newest first.
  Future<FeedPage<Post>> posts({int page = 1}) async {
    final res = await _dio.get<dynamic>('/api/posts',
        queryParameters: {'limit': postsPageSize, 'page': page});
    return _page(res.data, 'posts', page, Post.fromJson, (p) => p.isValid);
  }

  /// `GET /api/posts/<slug>`: the post with its `content`. Throws
  /// [ContentNotFound] on HTTP 404; any other failure propagates. An answer
  /// that is not a post (an error object sent with 200, the list envelope)
  /// is a [FormatException], as it is for the lists, not an empty post.
  ///
  /// An empty [slug] is [ContentNotFound] with nothing asked: its path would
  /// be `/api/posts/`, which is the list.
  Future<Post> post(String slug) async {
    if (slug.trim().isEmpty) throw ContentNotFound();
    try {
      final res =
          await _dio.get<dynamic>('/api/posts/${Uri.encodeComponent(slug)}');
      final data = res.data;
      if (data is! Map) {
        throw const FormatException('post: the answer is not an object');
      }
      final post = Post.fromJson(data);
      if (!post.isValid) {
        throw const FormatException('post: the answer is not a post');
      }
      return post;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) throw ContentNotFound();
      rethrow;
    }
  }

  /// `GET /api/wallpapers?limit=36&page=<page>[&type=IMAGE|VIDEO]`. A null
  /// [kind] is every wallpaper and sends no `type` at all.
  Future<FeedPage<Wallpaper>> wallpapers(
      {int page = 1, WallpaperKind? kind}) async {
    final res = await _dio.get<dynamic>('/api/wallpapers', queryParameters: {
      'limit': wallpapersPageSize,
      'page': page,
      // Case-sensitive on the server: any other value is silently ignored.
      if (kind != null) 'type': kind == WallpaperKind.video ? 'VIDEO' : 'IMAGE',
    });
    return _page(
        res.data, 'wallpapers', page, Wallpaper.fromJson, (w) => w.isValid);
  }

  /// Reads `{<key>: [...], total, pages}`, or a bare array (what the server
  /// sends when it does not see `page`), which is read as the last page.
  /// Entries that are not objects, or do not pass [valid], are dropped. An
  /// answer with no list in it is an error, not an empty feed.
  static FeedPage<T> _page<T>(
    Object? data,
    String key,
    int page,
    T Function(Map json) parse,
    bool Function(T item) valid,
  ) {
    final List<dynamic> raw;
    final int pages;
    final int? total;
    if (data is Map && data[key] is List) {
      raw = data[key] as List;
      pages = _int(data['pages']);
      total = _int(data['total']);
    } else if (data is List) {
      raw = data;
      pages = page;
      total = null;
    } else {
      throw FormatException('$key: the answer has no list');
    }
    final items = <T>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final item = parse(entry);
      if (valid(item)) items.add(item);
    }
    return FeedPage<T>(
        items: items, page: page, pages: pages, total: total ?? items.length);
  }

  static int _int(Object? v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0);
}
