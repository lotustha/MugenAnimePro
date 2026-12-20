import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/my_list_downloads_entry.dart';
import 'package:suraj_anime/app/modules/downloads/views/downloads_view.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_detail_view.dart';
import 'package:suraj_anime/app/modules/manga_downloads/views/manga_downloads_view.dart';
import 'package:suraj_anime/app/modules/manga_reader/bindings/manga_reader_binding.dart';
import 'package:suraj_anime/app/modules/manga_reader/controllers/manga_reader_controller.dart';
import 'package:suraj_anime/app/modules/manga_reader/views/manga_reader_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/volume_keys.dart';

import 'fake_manga_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0x49, 0x46, 0, 1];
const _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D];

String _url(String ch, int i) => 'https://img-r1.2xstorage.com/$ch/$i.jpg';

/// A CDN: serves [bodies] by URL (404 for anything else) after [delay],
/// recording every request and the peak number in flight.
class _Cdn implements HttpClientAdapter {
  final Map<String, List<int>> bodies = {};
  final requests = <RequestOptions>[];
  Duration delay = const Duration(milliseconds: 5);
  int _inFlight = 0;
  int maxInFlight = 0;

  /// Throws for every request (no network at all).
  bool offline = false;

  /// URLs containing any of these never answer (and ignore cancellation,
  /// like a dead connection a real adapter would never time out on).
  final stall = <String>{};

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    if (offline) throw const SocketException('offline');
    final url = options.uri.toString();
    if (stall.any(url.contains)) return Completer<ResponseBody>().future;
    _inFlight++;
    maxInFlight = math.max(maxInFlight, _inFlight);
    await Future.delayed(delay);
    _inFlight--;
    final b = bodies[options.uri.toString()];
    if (b == null) return ResponseBody.fromString('<html>404</html>', 404);
    return ResponseBody.fromBytes(b, 200);
  }

  @override
  void close({bool force = false}) {}

  List<String> get urls => [for (final r in requests) r.uri.toString()];
}

MangaDetail _detail({int n = 3}) => MangaDetail(
      title: 'Frieren',
      thumbnail: '',
      status: 'Ongoing',
      genres: const [],
      chapters: [
        for (var i = n; i >= 1; i--)
          MangaChapter('frieren/chapter-$i', 'Chapter $i',
              number: i.toDouble()),
      ],
    );

MangaChapter _ch(int i) =>
    MangaChapter('frieren/chapter-$i', 'Chapter $i', number: i.toDouble());

class _Env {
  final Directory root;
  final _Cdn cdn;
  final Map<String, List<String>> pages;
  final pageCalls = <String>[];
  Object? Function(String id)? pagesError;
  _Env(this.root, this.cdn, this.pages);

  /// Pages for [chapters] of `frieren`, [n] each, all served by the CDN.
  static Future<_Env> create({int n = 3}) async {
    final root = await Directory.systemTemp.createTemp('manga_dl_test');
    final cdn = _Cdn();
    final pages = <String, List<String>>{};
    for (var c = 1; c <= 3; c++) {
      final id = 'frieren/chapter-$c';
      pages[id] = [for (var i = 0; i < n; i++) _url('c$c', i)];
      for (final u in pages[id]!) {
        cdn.bodies[u] = _jpeg;
      }
    }
    return _Env(root, cdn, pages);
  }

  /// Page-list calls for these ids never answer.
  final stallPages = <String>{};

  MangaDownloads make({Duration? requestTimeout}) => Get.put(
        MangaDownloads(
          box: GetStorage(MangaDownloads.boxName),
          root: () async => root,
          requestTimeout:
              requestTimeout ?? MangaDownloads.defaultRequestTimeout,
          dio: Dio()..httpClientAdapter = cdn,
          fetchPages: (id) async {
            pageCalls.add(id);
            final e = pagesError?.call(id);
            if (e != null) throw e;
            if (stallPages.contains(id)) {
              return Completer<List<String>>().future;
            }
            return pages[id] ?? const [];
          },
        ),
        permanent: true,
      );

  /// Restart: a new service instance over the same box and folder.
  MangaDownloads restart() {
    Get.delete<MangaDownloads>(force: true);
    return make();
  }

  String dir(String chapterSlug) => '${root.path}/manga/frieren/$chapterSlug';
}

void _mockPathProvider() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.createTempSync('manga_gs').path,
  );
}

/// A 1×1 transparent PNG: reader pages never decode real files.
final _pixel = MemoryImage(Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]));

class _NoVolumeKeys implements VolumeKeySource {
  @override
  bool get supported => false;
  @override
  Stream<String> get presses => const Stream.empty();
  @override
  void claim() {}
  @override
  void release() {}
}

/// No network: every catalogue call throws, and every call is logged.
class _OfflineApi extends FakeMangaApi {
  final calls = <String>[];

  @override
  Future<List<String>> chapterPages(String chapterId) async {
    calls.add('pages:$chapterId');
    throw const MangaApiException(0, 'offline');
  }

  @override
  Future<MangaDetail> detail(String slug) async {
    calls.add('detail:$slug');
    throw const MangaApiException(0, 'offline');
  }

  @override
  Future<MangaProgressResult?> saveProgress(MangaProgressUpdate u) async =>
      null;
}

/// Records what the detail page queues instead of downloading.
class _RecordingDownloads extends MangaDownloads {
  _RecordingDownloads()
      : super(
          box: GetStorage(MangaDownloads.boxName),
          root: () async => Directory.systemTemp,
          fetchPages: (_) => Completer<List<String>>().future,
        );
  final queued = <List<String>>[];

  @override
  int enqueue(MangaDetail detail, String slug, List<MangaChapter> chapters) {
    queued.add([for (final c in chapters) c.id]);
    return chapters.length;
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _mockPathProvider();
    await GetStorage.init(MangaLocal.boxName);
    await GetStorage.init(MangaDownloads.boxName);
  });

  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
    await GetStorage(MangaDownloads.boxName).erase();
  });
  tearDown(Get.reset);

  group('paths', () {
    test('a chapter id <slug>/<chapter-slug> becomes two folders', () {
      expect(mangaDlChapterRelDir('frieren', 'frieren/chapter-12'),
          'manga/frieren/chapter-12');
      // The slug passed in wins over the id's prefix (canonical slugs).
      expect(mangaDlChapterRelDir('mp-1', 'frieren/chapter-1'),
          'manga/mp-1/chapter-1');
      // An id without a slash is its own chapter slug.
      expect(mangaDlChapterRelDir('x', 'c7'), 'manga/x/c7');
    });

    test('pages are 000, 001, …', () {
      expect(mangaDlPageBase(0), '000');
      expect(mangaDlPageBase(7), '007');
      expect(mangaDlPageBase(123), '123');
      expect(mangaDlPageBase(1234), '1234');
    });

    test('unsafe characters are folded, but never onto another id', () {
      final dir = mangaDlChapterRelDir('a/b', 'x/../y');
      expect(dir.contains('..'), isFalse);
      expect(dir.split('/'), hasLength(3));
      final ids = ['s/a b', 's/a_b', 's/a.b'];
      expect(
          {for (final id in ids) mangaDlChapterRelDir('s', id)}, hasLength(3));
      // Stable across calls (it names folders on disk).
      expect(mangaDlSafeSegment('a b'), mangaDlSafeSegment('a b'));
      expect(mangaDlSafeSegment('chapter-1'), 'chapter-1');
    });
  });

  group('looksLikeImage', () {
    test('accepts JPEG, PNG, GIF and WebP', () {
      expect(looksLikeImage(_jpeg), isTrue);
      expect(looksLikeImage(_png), isTrue);
      expect(looksLikeImage('GIF89a....'.codeUnits), isTrue);
      expect(
          looksLikeImage(
              [...'RIFF'.codeUnits, 1, 2, 3, 4, ...'WEBPVP8 '.codeUnits]),
          isTrue);
    });

    test('rejects error bodies and truncated data', () {
      expect(looksLikeImage(utf8.encode('<!DOCTYPE html><html>')), isFalse);
      expect(looksLikeImage(utf8.encode('{"error":"forbidden"}')), isFalse);
      expect(looksLikeImage(const []), isFalse);
      expect(looksLikeImage(const [0xFF, 0xD8]), isFalse);
    });
  });

  group('MangaDownloads', () {
    late _Env env;
    setUp(() async => env = await _Env.create(n: 7));
    tearDown(() async {
      try {
        await env.root.delete(recursive: true);
      } catch (_) {}
    });

    test('downloads a chapter: files, Referer, 3 at a time, index', () async {
      final dl = env.make();
      expect(dl.status('frieren/chapter-1').value, MangaDlState.none);
      env.cdn.bodies[_url('c1', 1)] = _png; // the extension follows the bytes

      expect(dl.enqueue(_detail(), 'frieren', [_ch(1)]), 1);
      expect(dl.status('frieren/chapter-1').value.isActive, isTrue);
      await dl.idle;

      expect(dl.status('frieren/chapter-1').value, MangaDlState.done);
      expect(env.cdn.requests, hasLength(7));
      for (final r in env.cdn.requests) {
        expect(r.headers['Referer'], 'https://www.mangabats.com/');
      }
      expect(env.cdn.maxInFlight, MangaDownloads.imageConcurrency);
      expect(MangaDownloads.imageConcurrency, 3);

      final files = dl.localPages('frieren/chapter-1')!;
      expect(files, hasLength(7));
      expect(files[0].path, '${env.dir('chapter-1')}/000.jpg');
      expect(files[1].path, '${env.dir('chapter-1')}/001.png');
      expect(files[6].path, '${env.dir('chapter-1')}/006.jpg');
      expect(files.every((f) => f.existsSync()), isTrue);

      // The index survives a restart.
      final again = env.restart();
      expect(again.status('frieren/chapter-1').value, MangaDlState.done);
      await again.ready;
      expect(again.localPages('frieren/chapter-1'), hasLength(7));
      final t = again.titles().single;
      expect(t.slug, 'frieren');
      expect(t.title, 'Frieren');
      expect(t.saved, 1);
      expect(t.bytes, 6 * _jpeg.length + _png.length);
    });

    test('one chapter at a time, in the order given', () async {
      final dl = env.make();
      final seen = <String>[];
      dl
          .status('frieren/chapter-1')
          .listen((s) => seen.add('1:${s.phase.name}'));
      dl
          .status('frieren/chapter-2')
          .listen((s) => seen.add('2:${s.phase.name}'));
      dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
      await dl.idle;
      expect(env.pageCalls, ['frieren/chapter-1', 'frieren/chapter-2']);
      // Chapter 2 starts only once chapter 1 is done.
      expect(
          seen.indexOf('2:downloading'), greaterThan(seen.indexOf('1:done')));
      expect(dl.status('frieren/chapter-2').value, MangaDlState.done);
      // Re-queueing a done chapter is a no-op.
      expect(dl.enqueue(_detail(), 'frieren', [_ch(1)]), 0);
    });

    test('resumes: pages on disk are not fetched again, a corrupt one is',
        () async {
      final d = Directory(env.dir('chapter-1'))..createSync(recursive: true);
      File('${d.path}/000.jpg').writeAsBytesSync(_jpeg);
      File('${d.path}/001.jpg').writeAsBytesSync(_jpeg);
      File('${d.path}/002.jpg').writeAsStringSync('<html>403</html>');
      final dl = env.make();
      dl.enqueue(_detail(), 'frieren', [_ch(1)]);
      await dl.idle;
      expect(dl.status('frieren/chapter-1').value, MangaDlState.done);
      expect(env.cdn.urls, isNot(contains(_url('c1', 0))));
      expect(env.cdn.urls, isNot(contains(_url('c1', 1))));
      expect(env.cdn.urls, contains(_url('c1', 2)));
      expect(env.cdn.requests, hasLength(5));
    });

    test('a failed image fails the chapter, keeps saved pages, retry resumes',
        () async {
      env.cdn.bodies.remove(_url('c1', 4));
      final dl = env.make();
      dl.enqueue(_detail(), 'frieren', [_ch(1)]);
      await dl.idle;
      final s = dl.status('frieren/chapter-1').value;
      expect(s.isFailed, isTrue);
      expect(s.error, MangaDlError.pages);
      expect(dl.localPages('frieren/chapter-1'), isNull);
      final kept = Directory(env.dir('chapter-1'))
          .listSync()
          .whereType<File>()
          .where((f) => !f.path.endsWith('.part'))
          .toList();
      expect(kept, isNotEmpty);

      env.cdn.bodies[_url('c1', 4)] = _jpeg;
      env.cdn.requests.clear();
      dl.retry('frieren/chapter-1');
      await dl.idle;
      expect(dl.status('frieren/chapter-1').value, MangaDlState.done);
      expect(env.cdn.requests.length, 7 - kept.length);
      expect(dl.localPages('frieren/chapter-1'), hasLength(7));
    });

    test('a chapter the server refuses fails as unavailable, no images',
        () async {
      env.pagesError =
          (_) => const MangaApiException(404, 'adult', unavailable: true);
      final dl = env.make();
      dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
      await dl.idle;
      expect(
          dl.status('frieren/chapter-1').value.error, MangaDlError.unavailable);
      expect(dl.status('frieren/chapter-2').value.isFailed, isTrue);
      expect(env.cdn.requests, isEmpty);
      expect(dl.titles().single.failed, 2);
    });

    test('delete removes files and the entry', () async {
      final dl = env.make();
      dl.enqueue(_detail(), 'frieren', [_ch(1)]);
      await dl.idle;
      await dl.delete('frieren/chapter-1');
      expect(dl.status('frieren/chapter-1').value, MangaDlState.none);
      expect(dl.localPages('frieren/chapter-1'), isNull);
      expect(Directory(env.dir('chapter-1')).existsSync(), isFalse);
      expect(dl.titles(), isEmpty);
      expect(dl.offlineDetail('frieren'), isNull);
    });

    test('chapterCounts: saved, running and failed, straight off the index',
        () async {
      env.pagesError = (id) =>
          id.endsWith('-3') ? const MangaApiException(0, 'offline') : null;
      final dl = env.make();
      expect(dl.chapterCounts, (saved: 0, active: 0, failed: 0));

      // Queued and downloading both count as running.
      dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2), _ch(3)]);
      expect(dl.chapterCounts, (saved: 0, active: 3, failed: 0));
      await dl.idle;
      // Chapter 3 failed: neither saved nor running.
      expect(dl.chapterCounts, (saved: 2, active: 0, failed: 1));
      expect(dl.titles().single.saved, 2);
      expect(dl.titles().single.failed, 1);

      await dl.delete('frieren/chapter-1');
      expect(dl.chapterCounts, (saved: 1, active: 0, failed: 1));
      // The index survives a restart, and so do the counts.
      expect(env.restart().chapterCounts, (saved: 1, active: 0, failed: 1));
    });

    test('localPages is null when a saved page went missing', () async {
      final dl = env.make();
      dl.enqueue(_detail(), 'frieren', [_ch(1)]);
      await dl.idle;
      File('${env.dir('chapter-1')}/003.jpg').deleteSync();
      expect(dl.localPages('frieren/chapter-1'), isNull);
    });

    test('the default Dio has connect and receive timeouts', () {
      final o = MangaDownloads.newDio().options;
      expect(o.connectTimeout, const Duration(seconds: 15));
      expect(o.receiveTimeout, const Duration(seconds: 30));
    });

    test('deleting a chapter stalled mid-page frees the queue', () async {
      env.cdn.stall.add('/c1/');
      final dl = env.make(); // default (long) timeout: only delete helps
      dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
      final end = DateTime.now().add(const Duration(seconds: 5));
      while (!env.cdn.urls.any((u) => u.contains('/c1/'))) {
        if (DateTime.now().isAfter(end)) fail('chapter 1 never started');
        await Future.delayed(const Duration(milliseconds: 10));
      }
      expect(dl.status('frieren/chapter-2').value, MangaDlState.queued);

      await dl.delete('frieren/chapter-1');
      await dl.idle.timeout(const Duration(seconds: 5));
      expect(dl.status('frieren/chapter-1').value, MangaDlState.none);
      expect(dl.status('frieren/chapter-2').value, MangaDlState.done);
      expect(dl.localPages('frieren/chapter-2'), hasLength(7));
    });

    test('a stalled page times out: that chapter fails, the next downloads',
        () async {
      env.cdn.stall.add(_url('c1', 3));
      final dl = env.make(requestTimeout: const Duration(milliseconds: 100));
      dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
      await dl.idle.timeout(const Duration(seconds: 10));
      final s1 = dl.status('frieren/chapter-1').value;
      expect(s1.isFailed, isTrue);
      expect(s1.error, MangaDlError.pages);
      expect(dl.status('frieren/chapter-2').value, MangaDlState.done);
    });

    test('a stalled page list times out too', () async {
      env.stallPages.add('frieren/chapter-1');
      final dl = env.make(requestTimeout: const Duration(milliseconds: 100));
      dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
      await dl.idle.timeout(const Duration(seconds: 10));
      expect(dl.status('frieren/chapter-1').value.error, MangaDlError.network);
      expect(dl.status('frieren/chapter-2').value, MangaDlState.done);
    });

    test('offlineDetail keeps the full chapter list for next / prev', () async {
      final dl = env.make();
      dl.enqueue(_detail(), 'frieren', [_ch(1)]);
      await dl.idle;
      final d = dl.offlineDetail('frieren')!;
      expect(d.title, 'Frieren');
      expect(nextChapter(d.chapters, 'frieren/chapter-1')?.id,
          'frieren/chapter-2');
    });
  });

  group('offline reader', () {
    testWidgets(
        'reads a downloaded chapter from localPages with no network, and '
        'opens the downloaded next chapter offline', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);

      late _Env env;
      late MangaDownloads dl;
      await tester.runAsync(() async {
        env = await _Env.create(n: 3);
        dl = env.make();
        dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
        await dl.idle;
        await dl.ready;
      });
      expect(dl.localPages('frieren/chapter-1'), hasLength(3));
      expect(dl.localPages('frieren/chapter-2'), hasLength(3));
      // From here on there is no network at all.
      env.cdn.offline = true;
      env.cdn.requests.clear();

      final api = _OfflineApi();
      Get.put<MangaApi>(api);
      final local = MangaLocal(box: GetStorage(MangaLocal.boxName));
      final shown = <String>[];
      final warmed = <String>[];
      await tester.pumpWidget(GetMaterialApp(
        home: const Scaffold(body: Text('downloads page')),
        getPages: [
          GetPage(
            name: Routes.READ_MANGA_PAGE,
            page: () => const MangaReaderView(),
            binding: MangaReaderBinding(
              create: (args) => MangaReaderController(
                args: args,
                local: local,
                volumeKeys: _NoVolumeKeys(),
                pageProvider: (src) {
                  shown.add(src);
                  return _pixel;
                },
                warmDisk: (src) async => warmed.add(src),
              ),
            ),
          ),
        ],
      ));
      openMangaReader(
          chapterId: 'frieren/chapter-1',
          title: 'Frieren',
          chapterTitle: 'Chapter 1',
          slug: 'frieren');
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final c = Get.find<MangaReaderController>(tag: 'frieren/chapter-1');
      expect(c.failed, isFalse);
      expect(c.pages, [
        for (final f in dl.localPages('frieren/chapter-1')!) f.path,
      ]);
      expect(api.calls.where((e) => e.startsWith('pages:')), isEmpty);
      expect(shown, isNotEmpty);
      expect(shown.every(isLocalPageSource), isTrue);
      expect(find.text('Couldn’t load this chapter.'), findsNothing);

      // Offline, next/prev still come from the downloaded title.
      expect(c.next?.id, 'frieren/chapter-2');
      // Near the end the next chapter is "prefetched": from disk only.
      c.onPageVisible(2);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(warmed, isEmpty);

      c.openChapter(c.next!);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final c2 = Get.find<MangaReaderController>(tag: 'frieren/chapter-2');
      expect(c2.failed, isFalse);
      expect(c2.pages, [
        for (final f in dl.localPages('frieren/chapter-2')!) f.path,
      ]);
      expect(c2.prev?.id, 'frieren/chapter-1');
      expect(api.calls.where((e) => e.startsWith('pages:')), isEmpty);
      expect(env.cdn.requests, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() async {
        try {
          await env.root.delete(recursive: true);
        } catch (_) {}
      });
    });
  });

  group('manga detail download controls', () {
    Map<String, dynamic> json(int n) => {
          'title': 'Frieren',
          'thumbnail': '',
          'status': 'Ongoing',
          'chapters': [
            for (var i = n; i >= 1; i--) {'id': 'c$i', 'number': '$i'},
          ],
        };

    Future<_RecordingDownloads> pump(WidgetTester tester,
        {Map<String, MangaDlState> states = const {},
        MangaReads? reads}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final dl = Get.put<MangaDownloads>(_RecordingDownloads(), permanent: true)
          as _RecordingDownloads;
      for (final e in states.entries) {
        dl.status(e.key).value = e.value;
      }
      final api = FakeMangaApi()
        ..readsData = reads
        ..detailFor = (_) => MangaDetail.fromJson(json(8));
      Get.put<MangaApi>(api);
      Get.put(
          MangaDetailController(
            routeSlug: 'frieren',
            local: MangaLocal(box: GetStorage(MangaLocal.boxName)),
            signedIn: () => true,
            setTopic: (_, __) async {},
            genreRecs: (_) async => const [],
          ),
          tag: 'frieren');
      await tester.pumpWidget(GetMaterialApp(
        home: const MangaDetailView(slug: 'frieren'),
        getPages: [
          GetPage(
              name: Routes.READ_MANGA_PAGE,
              page: () => const Scaffold(body: Text('reader page'))),
        ],
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      return dl;
    }

    testWidgets('each chapter row shows its download state', (tester) async {
      final dl = await pump(tester, states: {
        'c8': MangaDlState.done,
        'c7': MangaDlState.failed(MangaDlError.pages),
      });
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('chapter-dl-c8-done')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('chapter-dl-c7-failed')), findsOneWidget);
      final idle = find.byKey(const ValueKey('chapter-dl-c6-none'));
      // Rows are built as they come near the screen: scroll to this one.
      await tester.scrollUntilVisible(idle, 200,
          scrollable: find
              .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable))
              .first);
      expect(idle, findsOneWidget);
      await tester.ensureVisible(idle);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(idle);
      await tester.pump();
      expect(dl.queued.single, ['c6']);
    });

    testWidgets('the menu queues all, or all unread, oldest first',
        (tester) async {
      final dl = await pump(tester,
          states: {'c8': MangaDlState.done},
          reads: const MangaReads(chapterIds: {'c1', 'c2'}));
      final menu = find.byKey(const ValueKey('manga-download-menu'));
      await tester.ensureVisible(menu);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download all unread'));
      await tester.pumpAndSettle();
      expect(dl.queued.single, ['c3', 'c4', 'c5', 'c6', 'c7']);

      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download all'));
      await tester.pumpAndSettle();
      expect(dl.queued.last, ['c1', 'c2', 'c3', 'c4', 'c5', 'c6', 'c7']);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a free reader sees Download all with a VIP lock; a tap '
        'prompts VIP and queues nothing', (tester) async {
      var prompts = 0, asks = 0;
      MangaChapterGate.debugOverride = MangaChapterGate(
        adsEnabled: () => true,
        adFreeNow: () => true, // the window is not VIP
        checkPages: (_) async => true,
        unlock: (_) async => true,
        unavailable: () {},
        unlockDownload: (_) async {
          asks++;
          return true;
        },
        vipOnlyDownloadAll: () async => prompts++,
      );
      addTearDown(() => MangaChapterGate.debugOverride = null);
      final dl = await pump(tester);
      final menu = find.byKey(const ValueKey('manga-download-menu'));
      await tester.ensureVisible(menu);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('download-all-lock-Download all')),
          findsOneWidget);
      expect(find.text('Download all'), findsOneWidget,
          reason: 'locked, not hidden');
      await tester.tap(find.text('Download all'));
      await tester.pumpAndSettle();
      expect(prompts, 1);
      expect(asks, 0, reason: 'no ad');
      expect(dl.queued, isEmpty);
    });
  });

  group('downloads UI', () {
    late _Env env;
    late MangaDownloads dl;

    Future<void> seed(WidgetTester tester) async {
      await tester.runAsync(() async {
        env = await _Env.create(n: 2);
        env.pagesError = (id) =>
            id.endsWith('-2') ? const MangaApiException(0, 'offline') : null;
        dl = env.make();
        dl.enqueue(_detail(), 'frieren', [_ch(1), _ch(2)]);
        await dl.idle;
        await dl.ready;
      });
    }

    Future<void> cleanUp(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        try {
          await env.root.delete(recursive: true);
        } catch (_) {}
      });
    }

    testWidgets('the downloads page has a Manga section of titles',
        (tester) async {
      await seed(tester);
      await tester.pumpWidget(const GetMaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(child: MangaDownloadsSection()))));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Manga'), findsOneWidget);
      expect(find.text('Frieren'), findsOneWidget);
      expect(find.textContaining('1 chapter saved'), findsOneWidget);
      expect(find.textContaining('1 failed'), findsOneWidget);
      await cleanUp(tester);
    });

    testWidgets('My List\'s Downloads entry counts the saved chapters, live',
        (tester) async {
      // The row ties its last two words with a no-break space.
      const invitation = 'Save episodes to watch without\u00A0internet';
      await seed(tester);
      await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(body: MyListDownloadsEntry(onTap: () {}))));
      await tester.pump();
      // One saved; the failed one is not counted as saved.
      expect(find.text('1 chapter saved'), findsOneWidget);
      // Only the failed one is left: the Downloads page still lists it, so
      // the row does not invite a first download.
      await tester.runAsync(() => dl.delete('frieren/chapter-1'));
      await tester.pump();
      expect(find.text('1\u00A0unfinished'), findsOneWidget);
      expect(find.text(invitation), findsNothing);
      await tester.runAsync(() => dl.delete('frieren/chapter-2'));
      await tester.pump();
      expect(find.text(invitation), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cleanUp(tester);
    });

    testWidgets('the title page lists its chapters', (tester) async {
      await seed(tester);
      await tester.pumpWidget(
          const GetMaterialApp(home: MangaDownloadsView(slug: 'frieren')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(MangaChapterDownloadRow), findsNWidgets(2));
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Chapter 1'), findsOneWidget);
      await cleanUp(tester);
    });

    testWidgets('restyled: app bar, muted/danger labels, off-white read icon',
        (tester) async {
      await seed(tester);
      dl.status('frieren/chapter-2').value = MangaDlState.downloading(0.4);
      await tester.pumpWidget(
          const GetMaterialApp(home: MangaDownloadsView(slug: 'frieren')));
      await tester.pump();
      expect(find.byType(KiroPageAppBar), findsOneWidget);
      Color colourOf(String t) =>
          tester.widget<Text>(find.text(t)).style!.color!;
      expect(colourOf('Saved'), KiroTokens.onSurfaceVariant);
      expect(colourOf('Downloading'), KiroTokens.onSurfaceVariant);
      dl.status('frieren/chapter-2').value =
          MangaDlState.failed(MangaDlError.pages);
      await tester.pump();
      expect(colourOf('Failed'), KiroTokens.error);
      final read = tester.widget<Icon>(find.descendant(
          of: find.byTooltip('Read offline'), matching: find.byType(Icon)));
      expect(read.color, KiroTokens.onSurface);
      await cleanUp(tester);
    });

    for (final size in const [Size(776, 1242), Size(1164, 776)]) {
      testWidgets('a tablet $size: rows are a centred column at most 720 wide',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await seed(tester);
        await tester.pumpWidget(
            const GetMaterialApp(home: MangaDownloadsView(slug: 'frieren')));
        await tester.pump();
        for (final e in find.byType(MangaChapterDownloadRow).evaluate()) {
          final r = tester.getRect(find.byWidget(e.widget));
          expect(r.width, 720);
          expect(r.center.dx, size.width / 2);
        }
        // The list still spans the page, so it scrolls from the margins.
        expect(tester.getSize(find.byType(ListView)).width, size.width);
        expect(tester.takeException(), isNull);
        await cleanUp(tester);
      });
    }

    // Upright, and turned sideways (a medium window, still a phone: its
    // gutter there was always 20, so the rows sit 16 from the edge).
    for (final (size, side) in const [
      (Size(390, 844), 12.0),
      (Size(832, 384), 16.0)
    ]) {
      testWidgets('a phone $size: rows run edge to edge less $side, as before',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await seed(tester);
        await tester.pumpWidget(
            const GetMaterialApp(home: MangaDownloadsView(slug: 'frieren')));
        await tester.pump();
        final r = tester.getRect(find.byType(MangaChapterDownloadRow).first);
        expect(r.left, side);
        expect(r.right, size.width - side);
        expect(tester.takeException(), isNull);
        await cleanUp(tester);
      });
    }

    testWidgets('empty title shows the shared KiroEmptyState', (tester) async {
      await seed(tester);
      await tester.pumpWidget(
          const GetMaterialApp(home: MangaDownloadsView(slug: 'nothing')));
      await tester.pump();
      expect(find.byType(KiroEmptyState), findsOneWidget);
      expect(find.byType(KiroPageAppBar), findsOneWidget);
      await cleanUp(tester);
    });
  });
}
