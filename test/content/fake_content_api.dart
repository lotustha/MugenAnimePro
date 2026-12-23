import 'dart:async';

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';

/// An in-memory [MugenContentApi]. Every call is logged; nothing touches the
/// network. A gate, when set, holds a call until the test completes it; the
/// call then answers with whatever the fake holds at that moment.
class FakeContentApi extends MugenContentApi {
  FakeContentApi() : super(dio: Dio());

  // ---- posts ----
  /// Page number → its posts; a missing page is empty.
  Map<int, List<Post>> postPages = {};

  /// The `pages` every list answer reports.
  int postPagesTotal = 1;
  bool postsFail = false;
  Completer<void>? postsGate;
  final List<int> postCalls = [];

  // ---- one post ----
  /// Slug → the full post. A slug in neither map is not found.
  Map<String, Post> details = {};
  Set<String> missing = {};
  bool detailFails = false;
  Completer<void>? detailGate;
  final List<String> detailCalls = [];

  // ---- wallpapers ----
  /// Filter (null = All) → page number → its wallpapers.
  Map<WallpaperKind?, Map<int, List<Wallpaper>>> wallpaperPages = {};
  int wallpaperPagesTotal = 1;
  bool wallpapersFail = false;
  Completer<void>? wallpapersGate;
  final List<(WallpaperKind?, int)> wallpaperCalls = [];

  DioException _offline(String path) => DioException(
        requestOptions: RequestOptions(path: path),
        type: DioExceptionType.connectionError,
        message: 'fake: offline',
      );

  @override
  Future<FeedPage<Post>> posts({int page = 1}) async {
    postCalls.add(page);
    await postsGate?.future;
    if (postsFail) throw _offline('/api/posts');
    final items = postPages[page] ?? const <Post>[];
    return FeedPage<Post>(
      items: items,
      page: page,
      pages: postPagesTotal,
      total: postPages.values.fold<int>(0, (n, p) => n + p.length),
    );
  }

  @override
  Future<Post> post(String slug) async {
    detailCalls.add(slug);
    await detailGate?.future;
    if (missing.contains(slug)) throw ContentNotFound();
    if (detailFails) throw _offline('/api/posts/$slug');
    final found = details[slug];
    if (found == null) throw ContentNotFound();
    return found;
  }

  @override
  Future<FeedPage<Wallpaper>> wallpapers(
      {int page = 1, WallpaperKind? kind}) async {
    wallpaperCalls.add((kind, page));
    await wallpapersGate?.future;
    if (wallpapersFail) throw _offline('/api/wallpapers');
    final pages = wallpaperPages[kind] ?? const <int, List<Wallpaper>>{};
    final items = pages[page] ?? const <Wallpaper>[];
    return FeedPage<Wallpaper>(
      items: items,
      page: page,
      pages: wallpaperPagesTotal,
      total: pages.values.fold<int>(0, (n, p) => n + p.length),
    );
  }
}
