import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

/// Answers every request with the next canned (status, body) and records it.
class _StubAdapter implements HttpClientAdapter {
  final List<(int, Object?)> replies;
  final List<RequestOptions> requests = [];
  final List<Object?> bodies = [];
  _StubAdapter(this.replies);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    bodies.add(options.data);
    final (status, body) = replies.removeAt(0);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

const _referer = {'Referer': 'https://www.mangabats.com/'};

(MangaApi, _StubAdapter) _api(List<(int, Object?)> replies,
    {String? uid = 'user_1'}) {
  final adapter = _StubAdapter(replies);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
    ..httpClientAdapter = adapter;
  return (MangaApi(dio: dio, uid: () => uid), adapter);
}

void main() {
  setUp(ImageHeaders.clear);

  group('catalogue', () {
    test('detail(slug) hits /manga/detail?slug= and parses the chapters', () async {
      final (api, stub) = _api([
        (200, {
          'success': true,
          'data': {
            'slug': 'solo-leveling',
            'title': 'Solo Leveling',
            'thumbnail': 'https://img-r1.2xstorage.com/thumb/solo-leveling.webp',
            'status': 'Completed',
            'genres': ['Action'],
            'description': 'E-rank hunter.',
            'chapters': [
              {
                'id': 'solo-leveling/chapter-200',
                'number': '200',
                'number_float': 200.0,
                'title': 'Chapter 200',
                'date': '2025-09-20T14:03:09.000000Z',
              }
            ],
            'imageHeaders': _referer,
          }
        }),
      ]);
      final d = await api.detail('solo-leveling');
      final req = stub.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.path, '/manga/detail');
      expect(req.uri.queryParameters, {'slug': 'solo-leveling'});
      expect(d.title, 'Solo Leveling');
      expect(d.chapters.single.id, 'solo-leveling/chapter-200');
      expect(d.chapters.single.number, 200.0);
    });

    test('chapterPages sends the slash-carrying id encoded and returns images',
        () async {
      final (api, stub) = _api([
        (200, {
          'success': true,
          'data': {
            'id': 'solo-leveling/chapter-200',
            'title': 'Chapter 200',
            'images': [
              'https://img-r1.2xstorage.com/solo-leveling/200/0.webp',
              'https://img-r1.2xstorage.com/solo-leveling/200/1.webp',
            ],
            'imageHeaders': _referer,
          }
        }),
      ]);
      final pages = await api.chapterPages('solo-leveling/chapter-200');
      final req = stub.requests.single;
      expect(req.uri.path, '/manga/chapter');
      expect(req.uri.query, 'id=solo-leveling%2Fchapter-200');
      expect(req.uri.queryParameters['id'], 'solo-leveling/chapter-200');
      expect(pages, hasLength(2));
      expect(pages.first, endsWith('/200/0.webp'));
    });

    test('an unavailable 404 throws MangaApiException(unavailable: true)',
        () async {
      final (api, _) = _api([
        (404, {
          'success': false,
          'unavailable': true,
          'message': 'This title is not available.',
        }),
      ]);
      await expectLater(
        api.detail('some-adult-title'),
        throwsA(isA<MangaApiException>()
            .having((e) => e.status, 'status', 404)
            .having((e) => e.unavailable, 'unavailable', isTrue)
            .having((e) => e.message, 'message', 'This title is not available.')),
      );
    });

    test('a 502 failure throws a plain MangaApiException', () async {
      final (api, _) = _api([
        (502, {'success': false, 'message': 'Could not load manga.'}),
      ]);
      await expectLater(
        api.home(),
        throwsA(isA<MangaApiException>()
            .having((e) => e.status, 'status', 502)
            .having((e) => e.unavailable, 'unavailable', isFalse)),
      );
    });

    test('popularPage reads the cards and the pagination', () async {
      final (api, stub) = _api([
        (200, {
          'success': true,
          'data': {
            'data': [
              {'id': 'a', 'slug': 'a', 'title': 'A', 'thumbnail': '', 'status': ''},
            ],
            'pagination': {'current_page': 2, 'last_page': 2},
            'imageHeaders': _referer,
          }
        }),
      ]);
      final p = await api.popularPage(page: 2);
      expect(stub.requests.single.uri.path, '/manga/popular');
      expect(stub.requests.single.uri.queryParameters, {'page': '2'});
      expect(p.items.single.slug, 'a');
      expect(p.hasNextPage, isFalse);
    });

    test('searchPage sends the filters', () async {
      final (api, stub) = _api([
        (200, {
          'success': true,
          'data': {'data': [], 'pagination': {'current_page': 1, 'last_page': 1}}
        }),
      ]);
      await api.searchPage(
          MangaSearchQuery(genres: ['Drama', 'Action'], status: 'ongoing'));
      final req = stub.requests.single;
      expect(req.uri.path, '/manga/search');
      expect(req.uri.queryParameters,
          {'q': '', 'status': 'ongoing', 'genre': 'Action,Drama'});
    });
  });

  group('user data', () {
    test('saveProgress with no signed-in user makes no request and returns null',
        () async {
      final (api, stub) = _api([], uid: null);
      final r = await api.saveProgress(const MangaProgressUpdate(
          slug: 'solo-leveling',
          chapterId: 'solo-leveling/chapter-200',
          page: 3,
          totalPages: 10));
      expect(r, isNull);
      expect(stub.requests, isEmpty);
    });

    test('every user-data call is a silent no-op when signed out', () async {
      final (api, stub) = _api([], uid: null);
      expect(await api.continueReading(), isNull);
      expect(await api.history(), isNull);
      expect(await api.reads('solo-leveling'), isNull);
      expect(await api.streak(), isNull);
      expect(await api.readlist(), isNull);
      expect(await api.deleteHistory('solo-leveling'), isFalse);
      expect(await api.setReadlistStatus('solo-leveling', 'reading'), isFalse);
      expect(await api.removeFromReadlist('solo-leveling'), isFalse);
      expect(await api.setReadlistScore('solo-leveling', 8), isFalse);
      expect(await api.setReadlistNotify('solo-leveling', true), isNull);
      expect(stub.requests, isEmpty);
    });

    test('saveProgress posts the update with the uid', () async {
      final (api, stub) = _api([
        (200, {
          'success': true,
          'data': {
            'slug': 'solo-leveling',
            'chapterRead': true,
            'xpAwarded': 0,
            'streak': {'current': 2, 'best': 5, 'todayDone': true},
          }
        }),
      ]);
      final r = await api.saveProgress(const MangaProgressUpdate(
          slug: 'solo-leveling',
          chapterId: 'solo-leveling/chapter-200',
          page: 9,
          totalPages: 10,
          completed: true));
      final req = stub.requests.single;
      expect(req.method, 'POST');
      expect(req.uri.path, '/manga/progress');
      expect(stub.bodies.single, {
        'uid': 'user_1',
        'slug': 'solo-leveling',
        'chapterId': 'solo-leveling/chapter-200',
        'page': 9,
        'totalPages': 10,
        'completed': true,
      });
      expect(r?.chapterRead, isTrue);
      expect(r?.streak?.current, 2);
    });

    test('a failing user-data call is swallowed', () async {
      final (api, _) = _api([
        (500, {'success': false, 'message': 'Reading data is unavailable right now.'}),
        (401, {'success': false, 'message': 'Unknown account.'}),
      ]);
      expect(await api.streak(), isNull);
      expect(await api.setReadlistStatus('solo-leveling', 'reading'), isFalse);
    });

    test('readlist reads entries with uid in the query', () async {
      final (api, stub) = _api([
        (200, {
          'success': true,
          'data': {
            'entries': [
              {'mangaId': 'solo-leveling', 'title': 'S', 'status': 'reading'},
            ]
          }
        }),
      ]);
      final list = await api.readlist();
      expect(stub.requests.single.uri.path, '/manga/readlist');
      expect(stub.requests.single.uri.queryParameters, {'uid': 'user_1'});
      expect(list?.single.mangaId, 'solo-leveling');
    });

    test('readlist mutations post to their routes', () async {
      final ok = (200, {'success': true, 'data': {}});
      final (api, stub) = _api([
        ok,
        ok,
        ok,
        (200, {'success': true, 'data': {'notify': false}}),
        ok,
      ]);
      expect(
          await api.setReadlistStatus('solo-leveling', 'on_hold',
              title: 'Solo Leveling'),
          isTrue);
      expect(await api.removeFromReadlist('solo-leveling'), isTrue);
      expect(await api.setReadlistScore('solo-leveling', null), isTrue);
      expect(await api.setReadlistNotify('solo-leveling', false), isFalse);
      expect(await api.deleteHistory('solo-leveling'), isTrue);
      expect(stub.requests.map((r) => r.uri.path).toList(), [
        '/manga/readlist',
        '/manga/readlist',
        '/manga/readlist/score',
        '/manga/readlist/notify',
        '/manga/history/remove',
      ]);
      expect(stub.bodies[0], {
        'uid': 'user_1',
        'mangaId': 'solo-leveling',
        'status': 'on_hold',
        'title': 'Solo Leveling',
      });
      expect(stub.bodies[1],
          {'uid': 'user_1', 'mangaId': 'solo-leveling', 'status': null});
      expect(stub.bodies[2],
          {'uid': 'user_1', 'mangaId': 'solo-leveling', 'score': null});
      expect(stub.bodies[3],
          {'uid': 'user_1', 'mangaId': 'solo-leveling', 'notify': false});
      expect(stub.bodies[4], {'uid': 'user_1', 'slug': 'solo-leveling'});
    });
  });

  group('ImageHeaders', () {
    test('2xstorage hosts get the Referer before any registration', () {
      expect(ImageHeaders.forUrl('https://img-r1.2xstorage.com/x.webp'), _referer);
      // A CDN shard never seen in a catalogue payload (continue/history rows).
      expect(ImageHeaders.forUrl('https://img-r7.2xstorage.com/thumb/a.webp'),
          _referer);
      expect(ImageHeaders.forUrl('https://other.example/x.webp'), isNull);
      expect(ImageHeaders.forUrl('https://not2xstorage.com/x.webp'), isNull);
    });

    test('returns registered headers for a payload host', () {
      expect(ImageHeaders.forUrl('https://cdn.example/x.webp'), isNull);
      ImageHeaders.register({
        'images': ['https://cdn.example/solo-leveling/200/0.webp'],
        'imageHeaders': _referer,
      });
      expect(ImageHeaders.forUrl('https://cdn.example/x.webp'), _referer);
      expect(ImageHeaders.forUrl('https://other.example/x.webp'), isNull);
    });
  });
}
