import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';

/// Answers every request with the next canned (status, body) and records it.
class _StubAdapter implements HttpClientAdapter {
  final List<(int, Object?)> replies;
  final List<RequestOptions> requests = [];
  _StubAdapter(this.replies);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final (status, body) = replies.removeAt(0);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

(MugenContentApi, _StubAdapter) _api(List<(int, Object?)> replies) {
  final adapter = _StubAdapter(replies);
  final dio = Dio(BaseOptions(baseUrl: 'https://content.example.test'))
    ..httpClientAdapter = adapter;
  return (MugenContentApi(dio: dio), adapter);
}

Map<String, dynamic> _post(int n, {String? slug}) => {
      'id': 'id-$n',
      'title': 'Title $n',
      'slug': slug ?? 'slug-$n',
      'summary': 'Summary $n',
      'featuredImage': null,
      'createdAt': '2026-12-03T03:52:02.340Z',
    };

Map<String, dynamic> _image(int n) => {
      'id': 'img-$n',
      'title': 'Image $n',
      'fileUrl': 'https://w.wallhaven.cc/full/ab/wallhaven-ab000$n.jpg',
      'type': 'IMAGE',
      'sourceId': 'wh_ab000$n',
      'posterUrl': null,
      'hlsUrl': null,
      'transcodeStatus': null,
    };

Map<String, dynamic> _video(int n) => {
      'id': 'vid-$n',
      'title': 'Video $n',
      'fileUrl': 'https://v1.pinimg.com/videos/iht/expMp4/aa/bb/cc/v${n}_720w.mp4',
      'type': 'VIDEO',
      'sourceId': '61783764270532578$n',
      'posterUrl': 'https://mugenstream.fun/uploads/wallpapers/vid-$n/poster.jpg',
      'hlsUrl': 'https://mugenstream.fun/uploads/wallpapers/vid-$n/index.m3u8',
      'transcodeStatus': 'ready',
    };

void main() {
  test('the default client: mugenstream.fun, 10 s to connect, 15 s to answer',
      () {
    final options = MugenContentApi().options;
    expect(options.baseUrl, 'https://mugenstream.fun');
    expect(options.connectTimeout, const Duration(seconds: 10));
    expect(options.receiveTimeout, const Duration(seconds: 15));
  });


  test('the page sizes are the fixed ones', () {
    expect(MugenContentApi.postsPageSize, 20);
    expect(MugenContentApi.wallpapersPageSize, 36);
  });

  group('posts', () {
    test('page 2 asks /api/posts with limit 20 and the page', () async {
      final (api, stub) = _api([
        (200, {
          'posts': [_post(1), _post(2)],
          'total': 2494,
          'pages': 125,
        }),
      ]);
      final page = await api.posts(page: 2);
      final req = stub.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.path, '/api/posts');
      expect(req.queryParameters, {'limit': 20, 'page': 2});
      expect(req.uri.queryParameters, {'limit': '20', 'page': '2'});
      expect(page.items.map((p) => p.id), ['id-1', 'id-2']);
      expect(page.page, 2);
      expect(page.pages, 125);
      expect(page.total, 2494);
      expect(page.hasNext, isTrue);
    });

    test('the default page is 1', () async {
      final (api, stub) = _api([
        (200, {'posts': [_post(1)], 'total': 1, 'pages': 1}),
      ]);
      await api.posts();
      expect(stub.requests.single.queryParameters, {'limit': 20, 'page': 1});
    });

    test('the last page has no next', () async {
      final (api, _) = _api([
        (200, {'posts': [_post(1)], 'total': 2494, 'pages': 125}),
      ]);
      final page = await api.posts(page: 125);
      expect(page.items, hasLength(1));
      expect(page.hasNext, isFalse);
    });

    test('an empty page has no next, even before the last page number',
        () async {
      final (api, _) = _api([
        (200, {'posts': <Object>[], 'total': 2494, 'pages': 125}),
      ]);
      final page = await api.posts(page: 3);
      expect(page.items, isEmpty);
      expect(page.hasNext, isFalse);
    });

    test('a bare array is read, with no next page', () async {
      final (api, _) = _api([
        (200, [_post(1), _post(2), _post(3)]),
      ]);
      final page = await api.posts(page: 4);
      expect(page.items.map((p) => p.slug), ['slug-1', 'slug-2', 'slug-3']);
      expect(page.page, 4);
      expect(page.pages, 4);
      expect(page.total, 3);
      expect(page.hasNext, isFalse);
    });

    test('pages and total that are null count as 0', () async {
      final (api, _) = _api([
        (200, {'posts': [_post(1)], 'total': null, 'pages': null}),
      ]);
      final page = await api.posts();
      expect(page.pages, 0);
      expect(page.total, 0);
      expect(page.hasNext, isFalse);
    });

    test('an entry that is not an object, or has no slug, is dropped',
        () async {
      final (api, _) = _api([
        (200, {
          'posts': [
            'nope',
            7,
            null,
            _post(1),
            _post(2)..remove('slug'),
            _post(3, slug: ''),
            _post(4),
          ],
          'total': 4,
          'pages': 1,
        }),
      ]);
      final page = await api.posts();
      expect(page.items.map((p) => p.id), ['id-1', 'id-4']);
    });

    test('an answer with no list is an error, not an empty feed', () async {
      final (api, _) = _api([
        (200, {'error': 'nope'}),
        (200, 'maintenance'),
      ]);
      await expectLater(api.posts(), throwsA(isA<FormatException>()));
      await expectLater(api.posts(), throwsA(isA<FormatException>()));
    });

    test('a server error propagates', () async {
      final (api, _) = _api([(502, {'error': 'bad gateway'})]);
      await expectLater(api.posts(), throwsA(isA<DioException>()));
    });
  });

  group('post', () {
    test('asks /api/posts/<encoded slug> and carries the content', () async {
      final (api, stub) = _api([
        (200, {..._post(1, slug: 'a b'), 'content': '<p>Body</p>'}),
      ]);
      final p = await api.post('a b');
      final req = stub.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.path, '/api/posts/a%20b');
      expect(req.uri.hasQuery, isFalse);
      expect(p.slug, 'a b');
      expect(p.content, '<p>Body</p>');
    });

    test('a slug cannot escape its path segment', () async {
      final (api, stub) = _api([
        (200, {..._post(1), 'content': ''}),
      ]);
      await api.post('../wallpapers/x?y=1');
      expect(stub.requests.single.uri.path,
          '/api/posts/..%2Fwallpapers%2Fx%3Fy%3D1');
    });

    // A 200 that is not a post (an error object, the list envelope that an
    // empty slug's path can answer with) is a failure, as it is for the
    // lists: the article screen must not get an empty post.
    test('a 200 answer that is not a post is an error', () async {
      final (api, _) = _api([
        (200, {'error': 'x'}),
        (200, <String, dynamic>{}),
        (200, {'posts': <dynamic>[], 'total': 0, 'pages': 0}),
        (200, _post(1)..remove('title')),
      ]);
      for (var i = 0; i < 4; i++) {
        await expectLater(api.post('x'), throwsA(isA<FormatException>()),
            reason: 'answer $i');
      }
    });

    // `/api/posts/` is the list: it would answer an empty slug with every
    // post. There is no post without a slug, so nothing is asked.
    test('an empty slug is not found, and the network is not asked', () async {
      final (api, stub) = _api([
        (200, {
          'posts': [_post(1)],
          'total': 1,
          'pages': 1
        }),
      ]);
      for (final slug in ['', '   ']) {
        await expectLater(api.post(slug), throwsA(isA<ContentNotFound>()),
            reason: '"$slug"');
      }
      expect(stub.requests, isEmpty);
    });

    test('404 is ContentNotFound', () async {
      final (api, _) = _api([(404, {'error': 'Not found'})]);
      await expectLater(api.post('gone'), throwsA(isA<ContentNotFound>()));
    });

    test('500 is a DioException, not ContentNotFound', () async {
      final (api, _) = _api([(500, {'error': 'boom'})]);
      await expectLater(
          api.post('x'),
          throwsA(allOf(isA<DioException>(), isNot(isA<ContentNotFound>()))));
    });
  });

  group('wallpapers', () {
    test('All sends limit 36 and page 1 and no type', () async {
      final (api, stub) = _api([
        (200, {
          'wallpapers': [_image(1), _video(2)],
          'total': 793,
          'pages': 23,
        }),
      ]);
      final page = await api.wallpapers();
      final req = stub.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.path, '/api/wallpapers');
      expect(req.queryParameters, {'limit': 36, 'page': 1});
      expect(req.queryParameters.containsKey('type'), isFalse);
      expect(page.items.map((w) => w.id), ['img-1', 'vid-2']);
      expect(page.page, 1);
      expect(page.pages, 23);
      expect(page.total, 793);
      expect(page.hasNext, isTrue);
    });

    test('Live sends type VIDEO', () async {
      final (api, stub) = _api([
        (200, {'wallpapers': [_video(1)], 'total': 64, 'pages': 2}),
      ]);
      await api.wallpapers(page: 2, kind: WallpaperKind.video);
      expect(stub.requests.single.queryParameters,
          {'limit': 36, 'page': 2, 'type': 'VIDEO'});
    });

    test('Images sends type IMAGE', () async {
      final (api, stub) = _api([
        (200, {'wallpapers': [_image(1)], 'total': 729, 'pages': 21}),
      ]);
      await api.wallpapers(kind: WallpaperKind.image);
      expect(stub.requests.single.queryParameters,
          {'limit': 36, 'page': 1, 'type': 'IMAGE'});
    });

    test(
        'keeps an image with no thumbUrl and a video with no poster; drops an '
        'entry with no fileUrl', () async {
      final (api, _) = _api([
        (200, {
          'wallpapers': [
            _image(1),
            {..._video(2), 'posterUrl': null},
            {..._image(3), 'fileUrl': null},
            'nope',
            {..._image(4), 'id': null},
          ],
          'total': 5,
          'pages': 1,
        }),
      ]);
      final page = await api.wallpapers();
      expect(page.items.map((w) => w.id), ['img-1', 'vid-2']);
      expect(page.items.first.thumbUrl, '');
      expect(page.items.last.posterUrl, '');
      expect(page.items.last.isVideo, isTrue);
    });

    test('a bare array is read, with no next page', () async {
      final (api, _) = _api([
        (200, [_image(1)]),
      ]);
      final page = await api.wallpapers(page: 2);
      expect(page.items.single.id, 'img-1');
      expect(page.pages, 2);
      expect(page.total, 1);
      expect(page.hasNext, isFalse);
    });
  });
}
