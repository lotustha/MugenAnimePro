import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';

// Shared helpers for the News and Wallpapers tests. Nothing here touches the
// network: boxes live in a temp folder and images come from memory.

String? _storageDir;

/// A fresh, empty GetStorage box in a temp folder (`path_provider` mocked).
Future<GetStorage> tempBox(String name) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir =
      _storageDir ??= Directory.systemTemp.createTempSync('gs_content').path;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => dir,
  );
  await GetStorage.init(name);
  final box = GetStorage(name);
  await box.erase();
  return box;
}

/// A valid 1×1 transparent PNG.
final Uint8List kOnePixelPng = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// An image whose bytes do not decode. It fails from a microtask instead of
/// going through the engine's decoder, so the failure lands inside a
/// `pump()` (a real decode finishes on the engine's own clock, which fake
/// async never advances).
class BrokenImage extends ImageProvider<BrokenImage> {
  const BrokenImage();

  @override
  Future<BrokenImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<BrokenImage>(this);

  @override
  ImageStreamCompleter loadImage(
          BrokenImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future<ImageInfo>.error(
          const FormatException('test image: the bytes do not decode')));
}

/// Every [ContentImage] in the test loads a 1×1 PNG from memory.
void useFakeImages() {
  ContentImage.debugProvider = (_) => MemoryImage(kOnePixelPng);
  ContentImage.debugFileProvider = (_) => MemoryImage(kOnePixelPng);
  addTearDown(_resetImages);
}

/// Every [ContentImage] in the test fails to load: network pictures when
/// [network], pictures drawn from a file when [files].
void useBrokenImages({bool network = true, bool files = true}) {
  if (network) ContentImage.debugProvider = (_) => const BrokenImage();
  if (files) ContentImage.debugFileProvider = (_) => const BrokenImage();
  addTearDown(_resetImages);
}

void _resetImages() {
  ContentImage.debugProvider = null;
  ContentImage.debugFileProvider = null;
}

/// Post `p<n>` / `post-<n>`. No image unless the test passes one.
Post postFixture(int n, {String image = '', String? createdAt, String? title}) =>
    Post(
      id: 'p$n',
      title: title ?? 'Post $n',
      slug: 'post-$n',
      summary: 'Summary $n',
      imageUrl: image,
      createdAt: createdAt ?? '2026-12-03T03:52:02.340Z',
    );

/// Wallpaper `w<n>` in today's API shape: a wallhaven image by default, a
/// Pinterest image with [pinterest], a live one with [video]. As in the API,
/// none has a `thumbUrl` or `previewUrl` unless the test passes one.
Wallpaper wallpaperFixture(
  int n, {
  bool video = false,
  bool pinterest = false,
  bool poster = true,
  String thumbUrl = '',
  String previewUrl = '',
}) {
  final p = n.toString().padLeft(4, '0');
  if (video) {
    return Wallpaper(
      id: 'w$n',
      title: 'Live $n',
      kind: WallpaperKind.video,
      fileUrl:
          'https://v1.pinimg.com/videos/iht/expMp4/aa/bb/cc/vid${n}_720w.mp4',
      sourceId: '61783764270533$p',
      hlsUrl: 'https://mugenstream.fun/uploads/wallpapers/w$n/index.m3u8',
      hlsReady: true,
      posterUrl: poster
          ? 'https://mugenstream.fun/uploads/wallpapers/w$n/poster.jpg'
          : '',
      thumbUrl: thumbUrl,
      previewUrl: previewUrl,
    );
  }
  if (pinterest) {
    return Wallpaper(
      id: 'w$n',
      title: 'Pin $n',
      kind: WallpaperKind.image,
      fileUrl: 'https://i.pinimg.com/736x/aa/bb/cc/pin$n.jpg',
      sourceId: '61783764270532$p',
      thumbUrl: thumbUrl,
      previewUrl: previewUrl,
    );
  }
  return Wallpaper(
    id: 'w$n',
    title: 'Wallpaper $n',
    kind: WallpaperKind.image,
    fileUrl: 'https://w.wallhaven.cc/full/ab/wallhaven-ab$p.jpg',
    sourceId: 'wh_ab$p',
    thumbUrl: thumbUrl,
    previewUrl: previewUrl,
  );
}

List<int> _u32(int v) =>
    [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];

List<int> _u16(int v) => [(v >> 8) & 0xFF, v & 0xFF];

/// The first 24 bytes of a PNG that says it is [width]×[height]: the magic,
/// the IHDR chunk's length and name, and the two sizes. Not a picture.
Uint8List pngHeader(int width, int height) => Uint8List.fromList(<int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      ..._u32(width), ..._u32(height),
    ]);

/// The start of a JPEG that says it is [width]×[height]: SOI, a JFIF
/// segment, a quantisation table, then the frame header [sof] (`0xC0`
/// baseline, `0xC1` extended, `0xC2` progressive). Not a picture.
Uint8List jpegHeader(int width, int height, {int sof = 0xC2}) =>
    Uint8List.fromList(<int>[
      0xFF, 0xD8, //
      0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00,
      0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
      0xFF, 0xDB, 0x00, 0x43, ...List<int>.filled(65, 0x10),
      0xFF, sof, 0x00, 0x11, 0x08, ..._u16(height), ..._u16(width),
      0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
    ]);

/// Stands in for the originals cache: the `fetch` of a `WallpaperFiles`.
///
/// Every URL asked for is in [log]. A call reports [fractions], waits for
/// [gate] when there is one, throws when [fail], and otherwise answers with
/// a new file in [dir] holding [bytes]. While a call waits, [report] sends
/// it one more fraction.
class FakeWallpaperFetch {
  FakeWallpaperFetch(this.dir);

  final Directory dir;
  final List<String> log = [];

  /// Every file handed back, in order.
  final List<File> returned = [];

  /// Every URL the cache was told to forget.
  final List<String> forgotten = [];

  /// Every URL a caller said it was done with, once for each time.
  final List<String> released = [];
  Completer<void>? gate;
  bool fail = false;
  bool forgetFails = false;
  List<double?> fractions = const [];
  Uint8List bytes = kOnePixelPng;
  void Function(double? fraction)? _listener;
  int _next = 0;

  Future<File> call(
      String url, void Function(double? fraction) onProgress) async {
    log.add(url);
    _listener = onProgress;
    for (final f in fractions) {
      onProgress(f);
    }
    await gate?.future;
    if (fail) throw const SocketException('fake: offline');
    // Written at once: a widget test's fake clock never finishes real IO.
    final file = File('${dir.path}/original_${_next++}')
      ..writeAsBytesSync(bytes);
    returned.add(file);
    return file;
  }

  /// One more fraction for the call that is waiting.
  void report(double? fraction) => _listener?.call(fraction);

  void release(String url) => released.add(url);

  Future<void> forget(String url) async {
    forgotten.add(url);
    if (forgetFails) throw const FileSystemException('fake: cannot delete');
  }
}
