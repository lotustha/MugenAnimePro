import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/manga/reader_mode.dart' show ReaderScreen;
import 'package:suraj_anime/app/modules/manga_reader/bindings/manga_reader_binding.dart';
import 'package:suraj_anime/app/modules/manga_reader/controllers/manga_reader_controller.dart';
import 'package:suraj_anime/app/modules/manga_reader/views/manga_reader_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/volume_keys.dart';

import 'fake_manga_api.dart';

// What the reader leaves in Flutter's image cache when it closes: a decoded
// page is several MB, so the pages nobody will look at again are dropped,
// and nothing that is not a page of the closing chapter is touched.

const _ch1 = 'frieren/chapter-1';
const _ch2 = 'frieren/chapter-2';
const _pagesPerChapter = 12;

List<String> _pagesOf(String chapterId) => [
      for (var i = 1; i <= _pagesPerChapter; i++)
        'https://img-r1.2xstorage.com/$chapterId/$i.jpg',
    ];

class _ReaderApi extends FakeMangaApi {
  final progress = <MangaProgressUpdate>[];

  @override
  Future<List<String>> chapterPages(String chapterId) async =>
      _pagesOf(chapterId);

  @override
  Future<MangaProgressResult?> saveProgress(MangaProgressUpdate u) async {
    progress.add(u);
    return const MangaProgressResult();
  }
}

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

/// A page (or cover) that is decoded before anyone asks, cached under its
/// source: `MemoryImage` never hands over a frame under a widget test's
/// clock, and the image cache only keeps what has one.
class _Picture extends ImageProvider<_Picture> {
  const _Picture(this.src);
  final String src;

  static late ui.Image decoded;

  @override
  Future<_Picture> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_Picture>(this);

  @override
  ImageStreamCompleter loadImage(_Picture key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
          SynchronousFuture<ImageInfo>(ImageInfo(image: decoded.clone())));

  @override
  bool operator ==(Object other) => other is _Picture && other.src == src;

  @override
  int get hashCode => src.hashCode;
}

/// Puts [provider]'s picture in the image cache, as showing it once does.
void _decode(ImageProvider provider) {
  final stream = provider.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((_, __) {});
  stream.addListener(listener);
  stream.removeListener(listener);
}

/// Whether Flutter's image cache is holding [provider]'s decoded picture.
bool _cached(ImageProvider provider) {
  Object? key;
  provider.obtainKey(ImageConfiguration.empty).then((k) => key = k);
  return imageCache.statusForKey(key!).tracked;
}

MangaReaderController _reader(String chapterId) =>
    Get.find<MangaReaderController>(tag: chapterId);

Future<void> _pumpFor(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_ReaderApi> _pump(WidgetTester tester, {String mode = 'pagedLtr'}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final box = GetStorage(MangaLocal.boxName);
  await box.write('manga_reader_mode_frieren', mode);
  final api = _ReaderApi()
    ..detailFor = (slug) => MangaDetail.fromJson({
          'title': 'Frieren',
          'chapters': [
            for (var n = 3; n >= 1; n--)
              {'id': 'frieren/chapter-$n', 'number': '$n'},
          ],
        });
  Get.put<MangaApi>(api);
  final local = MangaLocal(box: box);
  await tester.pumpWidget(GetMaterialApp(
    home: const Scaffold(body: Text('detail page')),
    getPages: [
      GetPage(
        name: Routes.READ_MANGA_PAGE,
        page: () => const MangaReaderView(),
        binding: MangaReaderBinding(
          create: (args) => MangaReaderController(
            args: args,
            local: local,
            volumeKeys: _NoVolumeKeys(),
            pageProvider: _Picture.new,
            warmDisk: (_) async {},
          ),
        ),
      ),
    ],
  ));
  return api;
}

Future<MangaReaderController> _open(WidgetTester tester,
    {int? pageIndex}) async {
  Get.toNamed(Routes.READ_MANGA_PAGE,
      arguments: MangaReaderContext(
        chapterId: _ch1,
        displayTitle: 'Frieren',
        chapterTitle: 'Chapter 1',
        slug: 'frieren',
        pageIndex: pageIndex,
      ).toJson());
  await _pumpFor(tester, 10);
  return _reader(_ch1);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('manga_gs').path,
    );
    await GetStorage.init(MangaLocal.boxName);
    _Picture.decoded = await createTestImage(width: 1, height: 1);
  });

  setUp(() async {
    Get.reset();
    ReaderScreen.reset();
    imageCache.clear();
    imageCache.clearLiveImages();
    await GetStorage(MangaLocal.boxName).erase();
  });
  tearDown(Get.reset);

  testWidgets(
      'leaving the reader drops its decoded pages, except the ones around '
      'the page it resumes at', (tester) async {
    await _pump(tester);
    final c = await _open(tester);
    final pages = c.pages!;
    expect(pages, _pagesOf(_ch1));
    // The reader caps the decode width, so a page is cached under that cap.
    expect(c.decodeWidth, isNotNull);

    // A cover another screen is showing, and a page of another chapter.
    final cover = ResizeImage(
        const _Picture('https://img-r1.2xstorage.com/covers/frieren.jpg'),
        width: 300);
    final other = c.imageFor(_pagesOf(_ch2).first);
    _decode(cover);
    _decode(other);

    // Read through the chapter, then back to page 6.
    for (final src in pages) {
      _decode(c.imageFor(src));
    }
    c.goToPage(5);
    await _pumpFor(tester, 3);
    expect(c.page, 5);
    expect([for (final src in pages) _cached(c.imageFor(src))],
        everyElement(isTrue));
    final providers = [for (final src in pages) c.imageFor(src)];

    Get.back();
    await _pumpFor(tester, 10);
    expect(c.isClosed, isTrue);
    expect(find.text('detail page'), findsOneWidget);

    expect([
      for (var i = 0; i < providers.length; i++)
        if (_cached(providers[i])) i,
    ], [3, 4, 5, 6, 7]);
    expect(_cached(cover), isTrue);
    expect(_cached(other), isTrue);

    // Reopening resumes on that page, which is still decoded.
    final again = await _open(tester);
    expect(identical(again, c), isFalse);
    expect(again.page, 5);
    expect(_cached(again.imageFor(pages[5])), isTrue);
    expect(find.byKey(const ValueKey('reader-page-5')), findsOneWidget);
    Get.back();
    await _pumpFor(tester, 10);
  });

  testWidgets(
      'next chapter drops every page of the old chapter and none of the new',
      (tester) async {
    await _pump(tester);
    final first = await _open(tester);
    final old = [for (final src in first.pages!) first.imageFor(src)];
    for (final p in old) {
      _decode(p);
    }
    // The next chapter's first pages, decoded ahead for an instant open.
    final ahead = [
      for (final src in _pagesOf(_ch2).take(3)) first.imageFor(src),
    ];
    for (final p in ahead) {
      _decode(p);
    }
    first.goToPage(5);
    await _pumpFor(tester, 3);

    first.openChapter(first.next!);
    await _pumpFor(tester, 10);
    expect(first.isClosed, isTrue);
    final second = _reader(_ch2);
    expect(second.pages, _pagesOf(_ch2));

    expect([for (final p in old) _cached(p)], everyElement(isFalse));
    expect([for (final p in ahead) _cached(p)], everyElement(isTrue));
    expect(find.byKey(const ValueKey('reader-page-0')), findsOneWidget);

    Get.back();
    await _pumpFor(tester, 10);
    expect(second.isClosed, isTrue);
  });

  testWidgets('the vertical reader drops its pages the same way',
      (tester) async {
    await _pump(tester, mode: 'vertical');
    final c = await _open(tester);
    expect(c.mode, ReaderMode.vertical);
    final providers = [for (final src in c.pages!) c.imageFor(src)];
    for (final p in providers) {
      _decode(p);
    }
    expect(c.page, 0);

    Get.back();
    await _pumpFor(tester, 10);
    expect(c.isClosed, isTrue);
    expect([
      for (var i = 0; i < providers.length; i++)
        if (_cached(providers[i])) i,
    ], [0, 1, 2]);
  });

  testWidgets('a reader with no page list closes cleanly', (tester) async {
    await _pump(tester);
    final c = await _open(tester);
    // As after a failed load.
    c.pages = null;
    Get.back();
    await _pumpFor(tester, 10);
    expect(c.isClosed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
