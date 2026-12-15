import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/wallpaper_originals.dart';

import 'content_test_support.dart';

class _Response implements FileServiceResponse {
  _Response([Stream<List<int>>? body])
      : content = body ?? Stream.value(const [1, 2, 3]);

  @override
  final Stream<List<int>> content;
  @override
  int? get contentLength => 3;
  @override
  String? get eTag => 'tag';
  @override
  String get fileExtension => '.jpg';
  @override
  int get statusCode => 200;
  @override
  DateTime get validTill => DateTime(2030);
}

/// A host that never answers.
class _NeverService extends FileService {
  int calls = 0;
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    calls++;
    return Completer<FileServiceResponse>().future;
  }
}

class _OkService extends FileService {
  final response = _Response();
  final urls = <String>[];
  final sentHeaders = <Map<String, String>?>[];
  @override
  Future<FileServiceResponse> get(String url,
      {Map<String, String>? headers}) async {
    urls.add(url);
    sentHeaders.add(headers);
    return response;
  }
}

/// A host that answers when the test says so.
class _LateService extends FileService {
  final answer = Completer<FileServiceResponse>();
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) =>
      answer.future;
}

const _wait = Duration(seconds: 15);

void main() {
  group('TimedFileService', () {
    test('a host that never answers ends in a TimeoutException', () async {
      final never = _NeverService();
      final service = TimedFileService(
          inner: never, timeout: const Duration(milliseconds: 20));
      await expectLater(service.get('u'), throwsA(isA<TimeoutException>()));
      expect(never.calls, 1);
    });

    test('six fetches at a time and 15 seconds by default', () {
      final service = TimedFileService(inner: _NeverService());
      expect(service.concurrentFetches, 6);
      expect(service.timeout, const Duration(seconds: 15));
    });

    test('maxConcurrent sets the number of fetches at a time', () {
      expect(
          TimedFileService(inner: _NeverService(), maxConcurrent: 2)
              .concurrentFetches,
          2);
    });

    test('an inner that answers passes its response and headers through',
        () async {
      final ok = _OkService();
      final service = TimedFileService(
          inner: ok, timeout: const Duration(milliseconds: 200));
      final got = await service.get('https://x.test/a.jpg',
          headers: const {'Referer': 'r'});
      expect(ok.urls, ['https://x.test/a.jpg']);
      expect(ok.sentHeaders.single, {'Referer': 'r'});
      expect(got.statusCode, 200);
      expect(got.contentLength, 3);
      expect(got.eTag, 'tag');
      expect(got.fileExtension, '.jpg');
      expect(got.validTill, DateTime(2030));
      expect(await got.content.toList(), [
        [1, 2, 3]
      ]);
    });

    // The cache manager reads the body with no timeout of its own, and a
    // download that never ends keeps its slot: six of those and every later
    // tile of that cache waits for good.
    test('a body that stalls ends in a TimeoutException and lets go of the '
        'connection', () async {
      var done = false;
      fakeAsync((async) {
        var cancelled = false;
        final body =
            StreamController<List<int>>(onCancel: () => cancelled = true);
        final late = _LateService()..answer.complete(_Response(body.stream));
        final service = TimedFileService(inner: late, timeout: _wait);
        final got = <int>[];
        Object? error;
        service.get('u').then((r) => r.content.listen(got.addAll,
            onError: (Object e) => error = e, onDone: () => done = true));
        async.flushMicrotasks();

        body.add(const [1, 2]);
        async.elapse(const Duration(seconds: 14));
        expect(error, isNull);
        expect(got, [1, 2]);

        async.elapse(const Duration(seconds: 2));
        expect(error, isA<TimeoutException>());
        expect(cancelled, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
      // The end of the stream waits for the cancel, whose future belongs to
      // the root zone, so it arrives on the real event loop.
      await pumpEventQueue();
      expect(done, isTrue);
    });

    test('a body that keeps coming is not cut off, however long it takes',
        () async {
      var done = false;
      fakeAsync((async) {
        final body = StreamController<List<int>>();
        final late = _LateService()..answer.complete(_Response(body.stream));
        final service = TimedFileService(inner: late, timeout: _wait);
        final got = <int>[];
        Object? error;
        service.get('u').then((r) => r.content.listen(got.addAll,
            onError: (Object e) => error = e, onDone: () => done = true));
        async.flushMicrotasks();

        // Two minutes of download, never 15 s without a chunk.
        for (var i = 0; i < 12; i++) {
          async.elapse(const Duration(seconds: 10));
          body.add([i]);
        }
        body.close();
        async.flushMicrotasks();
        expect(error, isNull);
        expect(got, [for (var i = 0; i < 12; i++) i]);
        // Nothing is left ticking once the body has ended.
        expect(async.pendingTimers, isEmpty);
      });
      await pumpEventQueue();
      expect(done, isTrue);
    });

    test('an answer that comes after the timeout is closed, not left open',
        () {
      fakeAsync((async) {
        var listened = false;
        var cancelled = false;
        final body = StreamController<List<int>>(
            onListen: () => listened = true, onCancel: () => cancelled = true);
        final late = _LateService();
        final service = TimedFileService(inner: late, timeout: _wait);
        Object? error;
        service.get('u').then<void>((_) {}, onError: (Object e) {
          error = e;
        });
        async.elapse(const Duration(seconds: 16));
        expect(error, isA<TimeoutException>());
        expect(listened, isFalse);

        late.answer.complete(_Response(body.stream));
        async.flushMicrotasks();
        expect(listened, isTrue);
        expect(cancelled, isTrue);
      });
    });

    test('a failure that comes after the timeout is not reported to anyone', () {
      fakeAsync((async) {
        final late = _LateService();
        final service = TimedFileService(inner: late, timeout: _wait);
        Object? error;
        service.get('u').then<void>((_) {}, onError: (Object e) {
          error = e;
        });
        async.elapse(const Duration(seconds: 16));
        expect(error, isA<TimeoutException>());

        // An unhandled error here would fail the test's zone.
        late.answer.completeError(StateError('connection reset'));
        async.flushMicrotasks();
      });
    });
  });

  group('the three caches', () {
    setUpAll(() => tempBox('content_cache'));

    void expectConfig(
      CacheManager manager, {
      required String key,
      required Duration stale,
      required int files,
      required Duration timeout,
      required int concurrent,
    }) {
      final config = manager.config;
      expect(config.cacheKey, key);
      expect(config.stalePeriod, stale);
      expect(config.maxNrOfCacheObjects, files);
      final service = config.fileService;
      expect(service, isA<TimedFileService>());
      expect((service as TimedFileService).timeout, timeout);
      expect(service.concurrentFetches, concurrent);
    }

    test('news images: 200 files, 14 days, 15 s, six at a time', () {
      expectConfig(newsImageCache,
          key: 'surajNewsImages',
          stale: const Duration(days: 14),
          files: 200,
          timeout: const Duration(seconds: 15),
          concurrent: 6);
    });

    test('wallpaper thumbnails: 400 files, 14 days, 15 s, six at a time', () {
      expectConfig(wallpaperImageCache,
          key: 'surajWallpaperImages',
          stale: const Duration(days: 14),
          files: 400,
          timeout: const Duration(seconds: 15),
          concurrent: 6);
    });

    // Not a CacheManager: that one keeps every file it touched in the last
    // day whatever its limit, and cannot stop a download nobody waits for.
    test('wallpaper originals: a store of its own, 3 files, 30 s', () {
      expect(wallpaperOriginals.keep, 3);
      final service = wallpaperOriginals.service;
      expect(service, isA<TimedFileService>());
      expect(
          (service as TimedFileService).timeout, const Duration(seconds: 30));
    });

    test('ContentCache names the two image caches', () {
      expect(identical(ContentCache.news.manager, newsImageCache), isTrue);
      expect(identical(ContentCache.wallpapers.manager, wallpaperImageCache),
          isTrue);
      expect(ContentCache.values, hasLength(2));
    });
  });
}
