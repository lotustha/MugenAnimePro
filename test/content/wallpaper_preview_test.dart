import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_files.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpaper_preview_controller.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpaper_preview_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/overlay_icon_button.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../support/fake_video_platform.dart';
import 'content_test_support.dart';
import 'fake_content_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _full1 = 'https://w.wallhaven.cc/full/ab/wallhaven-ab0001.jpg';
const _thumb1 = 'https://th.wallhaven.cc/lg/ab/ab0001.jpg';
const _preview1 = 'https://mugenstream.fun/uploads/wallpapers/w1/preview.jpg';

const _loading = 'Loading full quality…';
const _downloading = 'Downloading…';
const _pictureFailed = 'Couldn’t load the full picture.';
const _tooLarge = 'This picture is too large to preview. Save and Set as '
    'wallpaper still use the full picture.';
const _liveHint = 'Live wallpapers can’t be set from here yet. Save the video '
    'and set it from your gallery.';
const _cantPlay = 'Preview can’t play on this device. You can still save it.';
const _saved = 'Saved to gallery. Look in the Mugen Pro album.';
const _denied =
    'Photo access needed. Allow photo access in Settings to save wallpapers.';
const _downloadFailed =
    'Couldn’t download. Check your connection and try again.';
const _saveFailed = 'Couldn’t save. Something went wrong. Try again.';
const _shareFailed = 'Couldn’t share. Something went wrong. Try again.';
const _setFailed =
    'Couldn’t set wallpaper. Save it and set it from your gallery instead.';
const _setOnLock = 'Wallpaper set on your lock screen.';

final _thumb = find.byKey(const ValueKey('wallpaper-thumb'));
final _poster = find.byKey(const ValueKey('wallpaper-poster'));
final _picture = find.byKey(const ValueKey('wallpaper-picture'));
final _player = find.byKey(const ValueKey('wallpaper-video'));
final _progress = find.byKey(const ValueKey('wallpaper-progress'));
final _caption = find.byKey(const ValueKey('wallpaper-caption'));
final _panel = find.byKey(const ValueKey('wallpaper-panel'));
final _actions = find.byKey(const ValueKey('wallpaper-actions'));
final _scrim = find.byKey(const ValueKey('wallpaper-scrim'));
final _top = find.byKey(const ValueKey('wallpaper-top'));
final _retry = find.widgetWithText(TextButton, 'Retry');

/// The top button that carries [icon].
Finder _overlay(IconData icon) => find.widgetWithIcon(OverlayIconButton, icon);

/// A live wallpaper whose own stream is not ready: it plays its mp4.
const _liveNotReady = Wallpaper(
  id: 'w9',
  title: 'Live 9',
  kind: WallpaperKind.video,
  fileUrl: 'https://v1.pinimg.com/videos/iht/expMp4/aa/bb/cc/vid9_720w.mp4',
  hlsUrl: 'https://mugenstream.fun/uploads/wallpapers/w9/index.m3u8',
  sourceId: '617837642705330009',
);

/// A picture that is decoded before anyone asks: `MemoryImage` never hands
/// over a frame under a widget test's clock, and the image cache only keeps
/// what has one.
class _Ready extends ImageProvider<_Ready> {
  const _Ready(this.picture, this.name);
  final ui.Image picture;
  final String name;

  @override
  Future<_Ready> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_Ready>(this);

  @override
  ImageStreamCompleter loadImage(_Ready key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
          SynchronousFuture<ImageInfo>(ImageInfo(image: picture.clone())));

  @override
  bool operator ==(Object other) => other is _Ready && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// A picture whose frame comes when the test says.
class _Later extends ImageProvider<_Later> {
  const _Later(this.frame);
  final Future<ImageInfo> frame;

  @override
  Future<_Later> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_Later>(this);

  @override
  ImageStreamCompleter loadImage(_Later key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(frame);
}

/// Whether Flutter's image cache is holding [provider]'s decoded picture.
bool _keptAlive(ImageProvider provider) {
  Object? key;
  provider.obtainKey(ImageConfiguration.empty).then((k) => key = k);
  return imageCache.statusForKey(key!).keepAlive;
}

/// A [WallpaperFiles] whose Save and Share answer what the test says, when
/// the test says. Downloads still go through the fake fetch.
class _CannedFiles extends WallpaperFiles {
  _CannedFiles(FakeWallpaperFetch fetch)
      : super(fetch: fetch.call, forget: fetch.forget, release: fetch.release);

  SaveOutcome saveOutcome = SaveOutcome.saved;
  ShareOutcome shareOutcome = ShareOutcome.shared;
  Completer<void>? gate;
  Object? error;
  int saves = 0;
  int shares = 0;

  @override
  Future<SaveOutcome> save(Wallpaper w,
      {Future<File> Function()? source}) async {
    saves++;
    await gate?.future;
    final e = error;
    if (e != null) throw e;
    return saveOutcome;
  }

  @override
  Future<ShareOutcome> share(Wallpaper w,
      {Future<File> Function()? source}) async {
    shares++;
    await gate?.future;
    final e = error;
    if (e != null) throw e;
    return shareOutcome;
  }
}

/// Stands in for the channel to Android's wallpaper manager: answers what
/// the test says, when the test says, and writes down what it was asked.
/// The wait after a wallpaper is set, already over: the marker goes in the
/// same turn the call returns. The tests of the wait itself pass their own.
Future<void> _atOnce() => SynchronousFuture<void>(null);

class _FakeSetter implements WallpaperSetter {
  _FakeSetter({this.supported = true});

  bool supported;
  Object? supportError;
  Completer<void>? supportGate;

  /// How many times the page asked whether the device can set wallpapers.
  int asked = 0;

  bool result = true;
  Object? error;
  Completer<void>? gate;
  final List<({String path, WallpaperTarget target})> calls = [];

  @override
  Future<bool> isSupported() async {
    asked++;
    await supportGate?.future;
    final e = supportError;
    if (e != null) throw e;
    return supported;
  }

  @override
  Future<bool> setImage(String path, WallpaperTarget target) async {
    calls.add((path: path, target: target));
    await gate?.future;
    final e = error;
    if (e != null) throw e;
    return result;
  }
}

/// Real time, for the plain tests: file IO and the fake player both answer
/// in a few turns of the event loop.
Future<void> _until(bool Function() done, String what) async {
  for (var i = 0; i < 3000 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(done(), isTrue, reason: 'timed out waiting for $what');
}

/// The same for a widget test, whose clock is a fake: real IO (reading the
/// file's head, copying it) only ends while real time passes, and what
/// waits for it only goes on at the next pump.
Future<void> _waitFor(
    WidgetTester tester, bool Function() done, String what) async {
  for (var i = 0; i < 1500 && !done(); i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
    await tester.pump();
  }
  expect(done(), isTrue, reason: 'timed out waiting for $what');
  await tester.pump();
}

String? _captionText(WidgetTester tester) =>
    _caption.evaluate().isEmpty ? null : tester.widget<Text>(_caption).data;

KiroPrimaryButton _primary(WidgetTester tester) =>
    tester.widget<KiroPrimaryButton>(find.byType(KiroPrimaryButton));

KiroSecondaryButton _secondary(WidgetTester tester) =>
    tester.widget<KiroSecondaryButton>(find.byType(KiroSecondaryButton));

Scaffold _scaffold(WidgetTester tester) =>
    tester.widget<Scaffold>(find.descendant(
        of: find.byType(WallpaperPreviewView),
        matching: find.byType(Scaffold)));

/// The chrome wrapper nearest above [of]: what hides it and stops its taps.
({bool ignoring, double opacity}) _chrome(WidgetTester tester, Finder of) => (
      ignoring: tester
          .widget<IgnorePointer>(
              find.ancestor(of: of, matching: find.byType(IgnorePointer)).first)
          .ignoring,
      opacity: tester
          .widget<AnimatedOpacity>(find
              .ancestor(of: of, matching: find.byType(AnimatedOpacity))
              .first)
          .opacity,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory temp;
  late FakeWallpaperFetch fetch;
  late FakeVideoPlatform platform;
  late List<String> launched;
  late List<({String path, bool video, List<int> bytes})> put;
  late List<({String path, String mime, String text})> shared;
  late bool allowed;
  Completer<void>? putGate;
  Completer<void>? shareGate;
  Object? putError;
  Object? shareError;

  setUp(Get.reset);
  setUp(() {
    root = Directory.systemTemp.createTempSync('wallpaper_preview');
    temp = Directory('${root.path}/tmp')..createSync();
    fetch = FakeWallpaperFetch(Directory('${root.path}/cache')..createSync());
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    launched = [];
    put = [];
    shared = [];
    allowed = true;
    putGate = null;
    shareGate = null;
    putError = null;
    shareError = null;
  });
  tearDown(() {
    Get.reset();
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// The real files class over the fake fetch, a temp folder, and a gallery
  /// and a share sheet that only write down what they were given.
  WallpaperFiles realFiles() => WallpaperFiles(
        fetch: fetch.call,
        forget: fetch.forget,
        release: fetch.release,
        tempDir: () async => temp,
        galleryAllowed: () async => allowed,
        galleryPut: (path, {required video}) async {
          final file = File(path);
          put.add((
            path: path,
            video: video,
            bytes: file.existsSync() ? file.readAsBytesSync() : const <int>[],
          ));
          await putGate?.future;
          final e = putError;
          if (e != null) throw e;
        },
        shareFile: (path, mime, text) async {
          shared.add((path: path, mime: mime, text: text));
          await shareGate?.future;
          final e = shareError;
          if (e != null) throw e;
        },
      );

  List<String> copiesLeft() {
    final dir = Directory('${temp.path}/wallpapers');
    return dir.existsSync()
        ? [for (final e in dir.listSync()) e.uri.pathSegments.last]
        : const <String>[];
  }

  /// A controller that is deleted when the test ends. [start] runs its
  /// `onInit`, as the page does. With no [setter] the device cannot set
  /// wallpapers, so the channel is never reached.
  WallpaperPreviewController make(
    Wallpaper w, {
    WallpaperFiles? files,
    bool start = true,
    WallpaperSetter? setter,
    GetStorage? box,
    Future<void> Function() settle = _atOnce,
  }) {
    final c = WallpaperPreviewController(
      wallpaper: w,
      files: files ?? realFiles(),
      launch: (url) async {
        launched.add(url);
        return true;
      },
      setter: setter ?? _FakeSetter(supported: false),
      box: box,
      settle: settle,
    );
    addTearDown(() async {
      if (!c.isClosed) c.onDelete();
      // A player's disposal takes a few turns; it must not run into the
      // next test's platform.
      await pumpEventQueue();
    });
    if (start) c.onStart();
    return c;
  }

  test('the route is registered with no binding', () {
    final pages = AppPages.routes
        .where((p) => p.name == Routes.WALLPAPER_PREVIEW)
        .toList();
    expect(pages, hasLength(1));
    expect(pages.single.binding, isNull);
    expect(pages.single.bindings, isEmpty);
    expect(pages.single.page(), isA<WallpaperPreviewView>());
  });

  test('the caption lines', () {
    expect(downloadCaption(null), 'Downloading…');
    expect(downloadCaption(0.42), 'Downloading… 42%');
    expect(downloadCaption(0), 'Downloading… 0%');
    expect(downloadCaption(1), 'Downloading… 100%');
    expect(loadingCaption(null), 'Loading full quality…');
    expect(loadingCaption(0.42), 'Loading full quality… 42%');
    expect(loadingCaption(0.999), 'Loading full quality… 100%');
    expect(WallpaperCaptions.pictureFailed, _pictureFailed);
    expect(WallpaperCaptions.tooLarge, _tooLarge);
    expect(WallpaperCaptions.cantPlay, _cantPlay);
    expect(WallpaperCaptions.liveHint, _liveHint);
    expect(WallpaperCaptions.saved, _saved);
    expect(WallpaperCaptions.denied, _denied);
    expect(WallpaperCaptions.downloadFailed, _downloadFailed);
    expect(WallpaperCaptions.saveFailed, _saveFailed);
    expect(WallpaperCaptions.shareFailed, _shareFailed);
    expect(WallpaperCaptions.setFailed, _setFailed);
  });

  group('fileFor: one download', () {
    test('asked twice while it runs, and once more after: one request',
        () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1), start: false);

      final first = c.fileFor('u');
      final second = c.fileFor('u');
      await pumpEventQueue();
      expect(fetch.log, ['u']);
      expect(c.fetching.value, isTrue);

      fetch.gate!.complete();
      final a = await first;
      final b = await second;
      expect(a.path, fetch.returned.single.path);
      expect(b.path, a.path);
      expect(c.fetching.value, isFalse);

      final third = await c.fileFor('u');
      expect(third.path, a.path);
      expect(fetch.log, ['u']);
    });

    test('a download that failed is tried again by the next call', () async {
      fetch.fail = true;
      final c = make(wallpaperFixture(1), start: false);

      await expectLater(c.fileFor('u'), throwsA(isA<SocketException>()));
      expect(fetch.log, ['u']);
      expect(c.fetching.value, isFalse);

      fetch.fail = false;
      final file = await c.fileFor('u');
      expect(fetch.log, ['u', 'u']);
      expect(file.path, fetch.returned.single.path);
    });

    test('fetching and progress follow the download and are reset after',
        () async {
      fetch.gate = Completer<void>();
      fetch.fractions = [0.1];
      final c = make(wallpaperFixture(1), start: false);
      expect(c.fetching.value, isFalse);
      expect(c.progress.value, isNull);

      final pending = c.fileFor('u');
      expect(c.fetching.value, isTrue);
      expect(c.progress.value, 0.1);
      fetch.report(0.42);
      expect(c.progress.value, 0.42);
      fetch.report(null);
      expect(c.progress.value, isNull);
      fetch.report(0.9);
      expect(c.progress.value, 0.9);

      fetch.gate!.complete();
      await pending;
      expect(c.fetching.value, isFalse);
      expect(c.progress.value, isNull);
    });

    test('a download that fails resets them too', () async {
      fetch.gate = Completer<void>();
      fetch.fail = true;
      final c = make(wallpaperFixture(1), start: false);

      final pending = c.fileFor('u');
      fetch.report(0.3);
      expect(c.fetching.value, isTrue);
      fetch.gate!.complete();
      await expectLater(pending, throwsA(anything));
      expect(c.fetching.value, isFalse);
      expect(c.progress.value, isNull);
    });

    test('two files at once: fetching until the second is in', () async {
      final c = make(wallpaperFixture(1), start: false);
      fetch.gate = Completer<void>();
      final slow = c.fileFor('slow');
      final gateOfSlow = fetch.gate!;
      fetch.gate = null;

      await c.fileFor('fast');
      expect(fetch.log, ['slow', 'fast']);
      expect(c.fetching.value, isTrue);

      gateOfSlow.complete();
      await slow;
      expect(c.fetching.value, isFalse);
    });

    // The files are in the temp folder, which the system may empty while
    // the page is open: every Save after that would copy a missing file.
    test('a cache file that has gone missing is fetched again', () async {
      final c = make(wallpaperFixture(1), start: false);
      final first = await c.fileFor('u');
      first.deleteSync();

      final again = await c.fileFor('u');
      expect(fetch.log, ['u', 'u']);
      expect(again.path, fetch.returned.last.path);
      expect(again.existsSync(), isTrue);
      // The hold on the file that went is given back.
      expect(fetch.released, ['u']);

      // And the new one is remembered as the first was.
      expect((await c.fileFor('u')).path, again.path);
      expect(fetch.log, hasLength(2));
    });

    test('two callers that find it gone make one new request', () async {
      final c = make(wallpaperFixture(1), start: false);
      (await c.fileFor('u')).deleteSync();

      final both = await Future.wait([c.fileFor('u'), c.fileFor('u')]);
      expect(both[0].path, both[1].path);
      expect(fetch.log, ['u', 'u']);
      expect(fetch.released, ['u']);
    });

    test('progress is kept between 0 and 1', () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1), start: false);
      final pending = c.fileFor('u');
      fetch.report(1.7);
      expect(c.progress.value, 1.0);
      fetch.report(-0.2);
      expect(c.progress.value, 0.0);
      fetch.report(double.nan);
      expect(c.progress.value, isNull);
      fetch.gate!.complete();
      await pending;
    });
  });

  group('an image', () {
    test('onInit downloads the original once and shows it', () async {
      final c = make(wallpaperFixture(1));
      expect(c.isUsable, isTrue);
      await _until(() => c.picture.value != null, 'the picture');

      expect(fetch.log, [_full1]);
      expect(c.picture.value!.path, fetch.returned.single.path);
      expect(c.pictureFailed.value, isFalse);
      expect(c.tooLarge.value, isFalse);
      expect(c.fetching.value, isFalse);
      expect(c.caption, isNull);
      // No player for a picture.
      expect(platform.created, isEmpty);
      expect(c.video.value, isNull);
    });

    test('with a previewUrl that smaller file is what it downloads', () async {
      final c = make(wallpaperFixture(1, previewUrl: _preview1));
      await _until(() => c.picture.value != null, 'the picture');
      expect(fetch.log, [_preview1]);
    });

    test('a Pinterest picture downloads its 736x file', () async {
      final c = make(wallpaperFixture(2, pinterest: true));
      await _until(() => c.picture.value != null, 'the picture');
      expect(fetch.log, ['https://i.pinimg.com/736x/aa/bb/cc/pin2.jpg']);
    });

    test('a download that fails: no picture, and it says so', () async {
      fetch.fail = true;
      final c = make(wallpaperFixture(1));
      await _until(() => c.pictureFailed.value, 'the failure');

      expect(c.picture.value, isNull);
      expect(c.fetching.value, isFalse);
      expect(c.caption, _pictureFailed);
    });

    test('retryPicture forgets the cached file and downloads again', () async {
      fetch.fail = true;
      final c = make(wallpaperFixture(1));
      await _until(() => c.pictureFailed.value, 'the failure');

      fetch.fail = false;
      await c.retryPicture();
      await _until(() => c.picture.value != null, 'the picture');

      expect(fetch.forgotten, [_full1]);
      expect(fetch.log, [_full1, _full1]);
      expect(c.pictureFailed.value, isFalse);
      expect(c.caption, isNull);
    });

    test('retryPicture after a file that would not decode asks again',
        () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');

      c.onPictureDecodeFailed();
      expect(c.picture.value, isNull);
      expect(c.pictureFailed.value, isTrue);
      expect(c.caption, _pictureFailed);
      // The damaged file is dropped from the cache at once, and the page's
      // hold on it with it: nothing reads it again.
      expect(fetch.forgotten, [_full1]);
      expect(fetch.released, [_full1]);

      await c.retryPicture();
      await _until(() => c.picture.value != null, 'the picture again');
      expect(fetch.forgotten, [_full1, _full1]);
      expect(fetch.released, [_full1]);
      expect(fetch.log, [_full1, _full1]);
      expect(c.picture.value!.path, fetch.returned.last.path);
      expect(c.pictureFailed.value, isFalse);
    });

    test('retryPicture still works when the cache cannot forget', () async {
      fetch.fail = true;
      fetch.forgetFails = true;
      final c = make(wallpaperFixture(1));
      await _until(() => c.pictureFailed.value, 'the failure');
      fetch.fail = false;
      await c.retryPicture();
      await _until(() => c.picture.value != null, 'the picture');
      expect(fetch.log, hasLength(2));
    });

    test('a PNG above 24 megapixels is not handed to the decoder', () async {
      fetch.bytes = pngHeader(10335, 4134);
      final c = make(wallpaperFixture(1));
      await _until(() => c.tooLarge.value, 'the size check');

      expect(c.picture.value, isNull);
      expect(c.pictureFailed.value, isFalse);
      expect(c.caption, _tooLarge);
      expect(fetch.log, [_full1]);
      // The file is still there for Save.
      expect(fetch.returned.single.existsSync(), isTrue);
    });

    test('a PNG of exactly 24 megapixels is shown', () async {
      fetch.bytes = pngHeader(6000, 4000);
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      expect(c.tooLarge.value, isFalse);
    });

    test('a huge JPEG is shown: it is scaled while it is decoded', () async {
      fetch.bytes = jpegHeader(12000, 8000);
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      expect(c.tooLarge.value, isFalse);
    });

    test('a retry of a too-large picture clears the flag while it loads',
        () async {
      fetch.bytes = pngHeader(10335, 4134);
      final c = make(wallpaperFixture(1));
      await _until(() => c.tooLarge.value, 'the size check');
      fetch.bytes = kOnePixelPng;
      await c.retryPicture();
      await _until(() => c.picture.value != null, 'the picture');
      expect(c.tooLarge.value, isFalse);
    });

    test('a page closed while its picture loads takes no late answer',
        () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1));
      await pumpEventQueue();
      expect(fetch.log, [_full1]);
      c.onDelete();
      fetch.gate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.picture.value, isNull);
      expect(c.pictureFailed.value, isFalse);
    });

    test('a wallpaper with no file to open does nothing and does not throw',
        () async {
      final c = make(const Wallpaper(id: '', title: '', fileUrl: ''));
      await pumpEventQueue();
      expect(c.isUsable, isFalse);
      expect(fetch.log, isEmpty);
      expect(platform.created, isEmpty);
      await c.save();
      await c.share();
      expect(put, isEmpty);
      expect(shared, isEmpty);
      expect(c.busy.value, WallpaperBusy.none);
    });
  });

  group('a live wallpaper', () {
    test('onInit downloads nothing and plays the ready stream, muted, looping',
        () async {
      platform.autoInitDuration = const Duration(seconds: 10);
      final w = wallpaperFixture(4, video: true);
      final c = make(w);
      expect(c.isUsable, isTrue);
      await _until(() => c.video.value != null, 'the player');

      expect(fetch.log, isEmpty);
      expect(platform.created, hasLength(1));
      expect(platform.created.single.uri, w.hlsUrl);
      final player = c.video.value!;
      expect(player.value.isInitialized, isTrue);
      await _until(() => player.value.isPlaying, 'play');
      expect(player.value.isLooping, isTrue);
      expect(player.value.volume, 0);
      expect(platform.order, contains('play ${platform.lastId}'));
      expect(c.muted.value, isTrue);
      expect(c.videoFailed.value, isFalse);
      expect(c.caption, _liveHint);
    });

    test('a stream that is not ready: the mp4 plays instead', () async {
      platform.autoInitDuration = const Duration(seconds: 10);
      final c = make(_liveNotReady);
      await _until(() => c.video.value != null, 'the player');
      expect(platform.created.single.uri, _liveNotReady.fileUrl);
      expect(fetch.log, isEmpty);
    });

    test('toggleMute flips the flag and the volume', () async {
      platform.autoInitDuration = const Duration(seconds: 10);
      final c = make(wallpaperFixture(4, video: true));
      await _until(() => c.video.value != null, 'the player');

      c.toggleMute();
      expect(c.muted.value, isFalse);
      await _until(() => c.video.value!.value.volume == 1, 'the volume');
      c.toggleMute();
      expect(c.muted.value, isTrue);
      await _until(() => c.video.value!.value.volume == 0, 'the volume');
    });

    test('a player that cannot start: the poster stays and it says so',
        () async {
      final c = make(wallpaperFixture(4, video: true));
      await _until(() => platform.created.isNotEmpty, 'the player');
      await pumpEventQueue();
      platform.emitError(platform.lastId);
      await _until(() => c.videoFailed.value, 'the failure');

      expect(c.video.value, isNull);
      expect(c.caption, _cantPlay);
      expect(fetch.log, isEmpty);
    });

    test('it pauses with the app and plays again when the app is back',
        () async {
      platform.autoInitDuration = const Duration(seconds: 10);
      final c = make(wallpaperFixture(4, video: true));
      await _until(() => c.video.value != null, 'the player');
      final player = c.video.value!;
      await _until(() => player.value.isPlaying, 'play');

      final binding = TestWidgetsFlutterBinding.instance;
      addTearDown(() =>
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _until(() => !player.value.isPlaying, 'pause');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _until(() => player.value.isPlaying, 'play again');
    });

    // video_player pauses and resumes a playing video by itself; what it
    // cannot know is that this player was about to be started.
    test(
        'a player that becomes ready while the app is in the background '
        'starts when the app is back, not before', () async {
      final c = make(wallpaperFixture(4, video: true));
      await _until(() => platform.created.isNotEmpty, 'the player');
      await pumpEventQueue();
      final id = platform.lastId;

      final binding = TestWidgetsFlutterBinding.instance;
      addTearDown(() =>
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      platform.emitInitialized(id, const Duration(seconds: 10));
      await _until(() => c.video.value != null, 'the player to be ready');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final player = c.video.value!;
      expect(player.value.isPlaying, isFalse);
      expect(platform.order, isNot(contains('play $id')));

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _until(() => player.value.isPlaying, 'play');
      expect(platform.order, contains('play $id'));
    });

    test('onClose disposes the one player', () async {
      platform.autoInitDuration = const Duration(seconds: 10);
      final c = make(wallpaperFixture(4, video: true));
      await _until(() => c.video.value != null, 'the player');
      final id = platform.lastId;

      c.onDelete();
      await _until(() => platform.disposed.contains(id), 'the disposal');
      expect(platform.created, hasLength(1));
    });

    test('a page closed before the player started disposes it all the same',
        () async {
      final c = make(wallpaperFixture(4, video: true));
      await _until(() => platform.created.isNotEmpty, 'the player');
      c.onDelete();
      await _until(
          () => platform.disposed.contains(platform.lastId), 'the disposal');
      expect(c.video.value, isNull);
    });
  });

  group('save and share', () {
    test('busy while it runs, and a second tap does not save twice', () async {
      final canned = _CannedFiles(fetch)..gate = Completer<void>();
      final c = make(wallpaperFixture(1), files: canned, start: false);
      expect(c.busy.value, WallpaperBusy.none);

      final running = c.save();
      expect(c.busy.value, WallpaperBusy.saving);
      await c.save();
      await c.share();
      expect(canned.saves, 1);
      expect(canned.shares, 0);
      expect(c.busy.value, WallpaperBusy.saving);

      canned.gate!.complete();
      await running;
      expect(c.busy.value, WallpaperBusy.none);
      expect(canned.saves, 1);
      expect(c.status.value, _saved);
    });

    test('share is busy "sharing" and a good share says nothing', () async {
      final canned = _CannedFiles(fetch)..gate = Completer<void>();
      final c = make(wallpaperFixture(1), files: canned, start: false);

      final running = c.share();
      expect(c.busy.value, WallpaperBusy.sharing);
      await c.save();
      expect(canned.saves, 0);
      canned.gate!.complete();
      await running;

      expect(c.busy.value, WallpaperBusy.none);
      expect(canned.shares, 1);
      expect(c.status.value, isNull);
    });

    test('each save outcome has its line', () async {
      final canned = _CannedFiles(fetch);
      final c = make(wallpaperFixture(1), files: canned, start: false);
      const lines = {
        SaveOutcome.saved: _saved,
        SaveOutcome.denied: _denied,
        SaveOutcome.downloadFailed: _downloadFailed,
        SaveOutcome.failed: _saveFailed,
      };
      expect(lines.keys, SaveOutcome.values);
      for (final entry in lines.entries) {
        canned.saveOutcome = entry.key;
        await c.save();
        expect(c.status.value, entry.value, reason: '${entry.key}');
        expect(c.busy.value, WallpaperBusy.none);
      }
    });

    test('each share outcome has its line', () async {
      final canned = _CannedFiles(fetch);
      final c = make(wallpaperFixture(1), files: canned, start: false);
      const lines = <ShareOutcome, String?>{
        ShareOutcome.shared: null,
        ShareOutcome.downloadFailed: _downloadFailed,
        ShareOutcome.failed: _shareFailed,
      };
      expect(lines.keys, ShareOutcome.values);
      for (final entry in lines.entries) {
        canned.shareOutcome = entry.key;
        await c.share();
        expect(c.status.value, entry.value, reason: '${entry.key}');
      }
    });

    test('an action that throws is the "failed" line, and busy is released',
        () async {
      final canned = _CannedFiles(fetch)..error = StateError('boom');
      final c = make(wallpaperFixture(1), files: canned, start: false);
      await c.save();
      expect(c.status.value, _saveFailed);
      expect(c.busy.value, WallpaperBusy.none);
      await c.share();
      expect(c.status.value, _shareFailed);
      expect(c.busy.value, WallpaperBusy.none);
    });

    test('the result line stays four seconds', () {
      fakeAsync((async) {
        final canned = _CannedFiles(fetch);
        final c = make(wallpaperFixture(1), files: canned, start: false);

        c.save();
        async.flushMicrotasks();
        expect(c.status.value, _saved);
        async.elapse(const Duration(milliseconds: 3900));
        expect(c.status.value, _saved);
        async.elapse(const Duration(milliseconds: 200));
        expect(c.status.value, isNull);
      });
    });

    test('the next action clears the line, and its own gets four seconds', () {
      fakeAsync((async) {
        final canned = _CannedFiles(fetch);
        final c = make(wallpaperFixture(1), files: canned, start: false);

        c.save();
        async.flushMicrotasks();
        expect(c.status.value, _saved);

        async.elapse(const Duration(seconds: 3));
        canned
          ..shareOutcome = ShareOutcome.failed
          ..gate = Completer<void>();
        c.share();
        async.flushMicrotasks();
        // Cleared while the next action runs.
        expect(c.status.value, isNull);
        canned.gate!.complete();
        async.flushMicrotasks();
        expect(c.status.value, _shareFailed);

        // The first line's timer would have ended here.
        async.elapse(const Duration(seconds: 2));
        expect(c.status.value, _shareFailed);
        async.elapse(const Duration(milliseconds: 2100));
        expect(c.status.value, isNull);
      });
    });

    test('closing the page cancels the timer and drops a late result', () {
      fakeAsync((async) {
        final canned = _CannedFiles(fetch);
        final c = make(wallpaperFixture(1), files: canned, start: false);
        c.save();
        async.flushMicrotasks();
        expect(async.pendingTimers, hasLength(1));
        c.onDelete();
        expect(async.pendingTimers, isEmpty);

        final late = _CannedFiles(fetch)..gate = Completer<void>();
        final d = make(wallpaperFixture(1), files: late, start: false);
        d.save();
        async.flushMicrotasks();
        d.onDelete();
        late.gate!.complete();
        async.flushMicrotasks();
        expect(d.status.value, isNull);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('Save after the picture has loaded saves that same file: one request',
        () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');

      await c.save();

      expect(fetch.log, [_full1]);
      expect(put, hasLength(1));
      expect(put.single.video, isFalse);
      expect(put.single.path, endsWith('kiro_wallpaper_w1.png'));
      expect(put.single.bytes, kOnePixelPng);
      expect(c.status.value, _saved);
      expect(copiesLeft(), isEmpty);
      expect(fetch.returned.single.existsSync(), isTrue);
    });

    test('Share after the picture has loaded shares that same file', () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');

      await c.share();

      expect(fetch.log, [_full1]);
      expect(shared.single.mime, 'image/png');
      expect(shared.single.text, contains('https://wallhaven.cc/w/ab0001'));
      expect(c.status.value, isNull);
      expect(copiesLeft(), isEmpty);
    });

    test('with a previewUrl, Save fetches the original as a second request',
        () async {
      final c = make(wallpaperFixture(1, previewUrl: _preview1));
      await _until(() => c.picture.value != null, 'the picture');
      expect(fetch.log, [_preview1]);

      await c.save();
      expect(fetch.log, [_preview1, _full1]);
      await c.share();
      // And once only: Share reuses what Save fetched.
      expect(fetch.log, [_preview1, _full1]);
      expect(put, hasLength(1));
      expect(shared, hasLength(1));
    });

    test('Save while the picture is still loading waits for that download',
        () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1));
      await pumpEventQueue();

      final saving = c.save();
      await pumpEventQueue();
      expect(fetch.log, [_full1]);
      expect(c.busy.value, WallpaperBusy.saving);
      expect(c.caption, _downloading);
      expect(put, isEmpty);

      fetch.gate!.complete();
      await saving;
      expect(fetch.log, [_full1]);
      expect(put, hasLength(1));
      expect(c.status.value, _saved);
    });

    test('Save of a picture too large to preview still saves the full file',
        () async {
      fetch.bytes = pngHeader(10335, 4134);
      final c = make(wallpaperFixture(1));
      await _until(() => c.tooLarge.value, 'the size check');

      await c.save();

      expect(fetch.log, [_full1]);
      expect(put.single.bytes, pngHeader(10335, 4134));
      expect(put.single.path, endsWith('.png'));
      expect(c.status.value, _saved);
    });

    test('Save video downloads the mp4, once, and Share reuses it', () async {
      platform.autoInitDuration = const Duration(seconds: 10);
      final w = wallpaperFixture(4, video: true);
      final c = make(w);
      await _until(() => c.video.value != null, 'the player');
      expect(fetch.log, isEmpty);

      await c.save();
      expect(fetch.log, [w.fileUrl]);
      expect(put.single.video, isTrue);
      expect(put.single.path, endsWith('kiro_wallpaper_w4.mp4'));

      await c.share();
      expect(fetch.log, [w.fileUrl]);
      expect(shared.single.mime, 'video/mp4');
    });

    test('a refused permission downloads nothing', () async {
      allowed = false;
      platform.autoInitDuration = const Duration(seconds: 10);
      final c = make(wallpaperFixture(4, video: true));
      await c.save();
      expect(c.status.value, _denied);
      expect(fetch.log, isEmpty);
    });

    test(
        'a download that fails for Save is its own line; a Save that then '
        'works brings the picture too, with no request of its own', () async {
      fetch.fail = true;
      final c = make(wallpaperFixture(1));
      await _until(() => c.pictureFailed.value, 'the failure');

      await c.save();
      expect(c.status.value, _downloadFailed);
      expect(fetch.log, [_full1, _full1]);
      expect(c.pictureFailed.value, isTrue);

      fetch.fail = false;
      await c.save();
      expect(c.status.value, _saved);
      expect(fetch.log, [_full1, _full1, _full1]);

      // The file Save fetched is the preview's file: it is shown.
      await _until(() => c.picture.value != null, 'the picture');
      expect(c.pictureFailed.value, isFalse);
      expect(fetch.log, hasLength(3));
      expect(fetch.forgotten, isEmpty);
    });

    // The spec: after a picture that will not decode, Save and Share each
    // try the download again. The file that failed is not what is saved.
    test(
        'a file that would not decode is not what Save saves: it downloads '
        'again, and the new file is shown', () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      final damaged = c.picture.value!;
      c.onPictureDecodeFailed();
      expect(fetch.forgotten, [_full1]);

      fetch.bytes = jpegHeader(736, 1308);
      await c.save();

      expect(c.status.value, _saved);
      expect(fetch.log, [_full1, _full1]);
      expect(put.single.bytes, jpegHeader(736, 1308));
      expect(put.single.path, endsWith('kiro_wallpaper_w1.jpg'));
      // The file Save fetched is the preview's file: it is shown.
      await _until(() => c.picture.value != null, 'the new picture');
      expect(c.picture.value!.path, fetch.returned.last.path);
      expect(c.picture.value!.path, isNot(damaged.path));
      expect(c.pictureFailed.value, isFalse);
      expect(fetch.log, hasLength(2));
    });

    test('Share after a file that would not decode downloads again too',
        () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      c.onPictureDecodeFailed();

      await c.share();
      expect(fetch.log, [_full1, _full1]);
      expect(shared, hasLength(1));
    });

    test(
        'with a preview file of its own, a decode failure drops that file '
        'and leaves the original alone', () async {
      final c = make(wallpaperFixture(1, previewUrl: _preview1));
      await _until(() => c.picture.value != null, 'the picture');
      await c.save();
      expect(fetch.log, [_preview1, _full1]);

      c.onPictureDecodeFailed();
      expect(fetch.forgotten, [_preview1]);
      expect(fetch.released, [_preview1]);

      await c.save();
      expect(c.status.value, _saved);
      expect(fetch.log, [_preview1, _full1]);
      expect(c.pictureFailed.value, isTrue);
    });

    test('Save after the system cleared the cache downloads again and saves',
        () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      fetch.returned.single.deleteSync();

      await c.save();
      expect(c.status.value, _saved);
      expect(fetch.log, [_full1, _full1]);
      expect(put.single.bytes, kOnePixelPng);
    });
  });

  // Set hands Android the originals-cache file where it is: no copy, and
  // (when the preview has loaded) no download. Android may restart the app
  // when the wallpaper changes, so a marker is in the box for as long as the
  // call runs: what the next start finds if this one never hears the answer.
  group('set as wallpaper', () {
    late GetStorage box;
    late _FakeSetter setter;
    late List<Object?> written;
    late VoidCallback stopListening;

    setUp(() async {
      box = await tempBox('wallpaper_preview_set');
      setter = _FakeSetter();
      written = [];
      stopListening = box.listenKey(WallpaperSetMarker.key, (value) {
        if (value != null) written.add(value);
      });
    });
    tearDown(() => stopListening());

    Object? marker() => box.read<dynamic>(WallpaperSetMarker.key);

    test('canSet is what the device answers, asked once, for an image',
        () async {
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      expect(c.canSet.value, isFalse);
      await _until(() => c.canSet.value, 'the answer');
      expect(setter.asked, 1);
    });

    test('a device that cannot set wallpapers: canSet stays false', () async {
      setter.supported = false;
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      expect(setter.asked, 1);
      expect(c.canSet.value, isFalse);
    });

    test('a platform that throws when asked: canSet stays false, no throw',
        () async {
      setter.supportError = PlatformException(code: 'dead');
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      expect(setter.asked, 1);
      expect(c.canSet.value, isFalse);
    });

    test('an answer that comes after the page closed changes nothing',
        () async {
      setter.supportGate = Completer<void>();
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await pumpEventQueue();
      c.onDelete();
      setter.supportGate!.complete();
      await pumpEventQueue();
      expect(c.canSet.value, isFalse);
    });

    test('a live wallpaper is never asked about, and setAs does nothing',
        () async {
      final c =
          make(wallpaperFixture(4, video: true), setter: setter, box: box);
      await pumpEventQueue();
      expect(setter.asked, 0);
      expect(c.canSet.value, isFalse);

      await c.setAs(WallpaperTarget.home);
      expect(setter.calls, isEmpty);
      expect(fetch.log, isEmpty);
      expect(written, isEmpty);
      expect(c.busy.value, WallpaperBusy.none);
      expect(c.status.value, isNull);
    });

    test(
        'after the picture has loaded: that same file, no download, no copy, '
        'and a marker for as long as Android works', () async {
      setter.gate = Completer<void>();
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      final before = DateTime.now().millisecondsSinceEpoch;

      final setting = c.setAs(WallpaperTarget.lock);
      expect(c.busy.value, WallpaperBusy.setting);
      await _until(() => setter.calls.isNotEmpty, 'the channel call');
      // The file is on hand: the spinner is enough, no download line.
      expect(c.caption, isNull);
      expect(setter.calls.single.path, fetch.returned.single.path);
      expect(setter.calls.single.target, WallpaperTarget.lock);
      final pending = marker();
      expect(pending, isA<Map<dynamic, dynamic>>());
      expect((pending! as Map)['target'], 'lock');
      expect((pending as Map)['at'], greaterThanOrEqualTo(before));
      expect(c.busy.value, WallpaperBusy.setting);

      setter.gate!.complete();
      await setting;
      expect(marker(), isNull);
      expect(written, hasLength(1));
      expect(c.busy.value, WallpaperBusy.none);
      expect(c.status.value, _setOnLock);
      expect(setter.calls, hasLength(1));
      // Set downloaded nothing, copied nothing and deleted nothing.
      expect(fetch.log, [_full1]);
      expect(fetch.returned.single.existsSync(), isTrue);
      expect(Directory('${temp.path}/wallpapers').existsSync(), isFalse);
      expect(put, isEmpty);
      expect(shared, isEmpty);
      expect(fetch.released, isEmpty);
      expect(fetch.forgotten, isEmpty);
    });

    test('each target goes to Android and has its line', () async {
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      const lines = {
        WallpaperTarget.home: 'Wallpaper set on your home screen.',
        WallpaperTarget.lock: 'Wallpaper set on your lock screen.',
        WallpaperTarget.both: 'Wallpaper set on your home and lock screen.',
      };
      expect(lines.keys, WallpaperTarget.values);
      for (final entry in lines.entries) {
        await c.setAs(entry.key);
        expect(setter.calls.last.target, entry.key);
        expect(c.status.value, entry.value, reason: '${entry.key}');
        expect(marker(), isNull);
      }
      expect(setter.calls, hasLength(3));
      expect(fetch.log, [_full1]);
      expect([for (final w in written) (w! as Map)['target']],
          ['home', 'lock', 'both']);
    });

    test(
        'while the picture is still downloading: it waits for that download, '
        'and Android is not called until the file is there', () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await pumpEventQueue();

      final setting = c.setAs(WallpaperTarget.lock);
      await pumpEventQueue();
      expect(c.busy.value, WallpaperBusy.setting);
      expect(c.caption, _downloading);
      fetch.report(0.42);
      expect(c.caption, 'Downloading… 42%');
      expect(setter.calls, isEmpty);
      expect(written, isEmpty);
      expect(fetch.log, [_full1]);

      fetch.gate!.complete();
      await setting;
      expect(setter.calls.single.path, fetch.returned.single.path);
      expect(setter.calls.single.target, WallpaperTarget.lock);
      expect(fetch.log, [_full1]);
      expect(c.status.value, _setOnLock);
      expect(marker(), isNull);
    });

    test('with a previewUrl, Set fetches the original as a second request',
        () async {
      final c = make(wallpaperFixture(1, previewUrl: _preview1),
          setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      expect(fetch.log, [_preview1]);

      await c.setAs(WallpaperTarget.home);
      expect(fetch.log, [_preview1, _full1]);
      expect(setter.calls.single.path, fetch.returned.last.path);
      // And once only: Save reuses what Set fetched.
      await c.save();
      expect(fetch.log, [_preview1, _full1]);
    });

    test('a Pinterest picture sets its 736x file, the one it showed', () async {
      final c =
          make(wallpaperFixture(2, pinterest: true), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      await c.setAs(WallpaperTarget.both);
      expect(fetch.log, ['https://i.pinimg.com/736x/aa/bb/cc/pin2.jpg']);
      expect(setter.calls.single.path, fetch.returned.single.path);
    });

    test('Set of a picture too large to preview still sets the full file',
        () async {
      fetch.bytes = pngHeader(10335, 4134);
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.tooLarge.value, 'the size check');
      await c.setAs(WallpaperTarget.home);
      expect(fetch.log, [_full1]);
      expect(setter.calls.single.path, fetch.returned.single.path);
      expect(c.status.value, 'Wallpaper set on your home screen.');
    });

    test('Android answers false: the set-failed line, busy released, no marker',
        () async {
      setter.result = false;
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');

      await c.setAs(WallpaperTarget.home);
      expect(setter.calls, hasLength(1));
      expect(c.status.value, _setFailed);
      expect(c.busy.value, WallpaperBusy.none);
      expect(marker(), isNull);
      expect(written, hasLength(1));
      // The file is kept for a Save.
      expect(fetch.returned.single.existsSync(), isTrue);
      expect(fetch.forgotten, isEmpty);
    });

    test('a channel that throws: the same line, and the marker is cleared',
        () async {
      setter.error = StateError('boom');
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');

      await c.setAs(WallpaperTarget.both);
      expect(setter.calls, hasLength(1));
      expect(c.status.value, _setFailed);
      expect(c.busy.value, WallpaperBusy.none);
      expect(marker(), isNull);
      expect(written, hasLength(1));
    });

    test(
        'offline (the picture, and again for Set): the download-failed line, '
        'Android is never called and no marker is ever written', () async {
      fetch.fail = true;
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.pictureFailed.value, 'the failure');

      await c.setAs(WallpaperTarget.home);
      expect(fetch.log, [_full1, _full1]);
      expect(c.status.value, _downloadFailed);
      expect(c.busy.value, WallpaperBusy.none);
      expect(setter.calls, isEmpty);
      expect(written, isEmpty);
      expect(marker(), isNull);
    });

    test('Set after a file that would not decode downloads again', () async {
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      c.onPictureDecodeFailed();

      await c.setAs(WallpaperTarget.home);
      expect(fetch.log, [_full1, _full1]);
      expect(setter.calls.single.path, fetch.returned.last.path);
    });

    test('ignored while a Save runs: nothing is asked of Android', () async {
      final canned = _CannedFiles(fetch)..gate = Completer<void>();
      final c = make(wallpaperFixture(1),
          files: canned, setter: setter, box: box, start: false);

      final saving = c.save();
      await c.setAs(WallpaperTarget.home);
      expect(c.busy.value, WallpaperBusy.saving);
      expect(setter.calls, isEmpty);
      expect(written, isEmpty);

      canned.gate!.complete();
      await saving;
      expect(setter.calls, isEmpty);
    });

    test('while it sets, a second Set, a Save, a Share and a Retry do nothing',
        () async {
      setter.gate = Completer<void>();
      final canned = _CannedFiles(fetch);
      final c =
          make(wallpaperFixture(1), files: canned, setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');

      final setting = c.setAs(WallpaperTarget.home);
      await _until(() => setter.calls.isNotEmpty, 'the channel call');
      await c.setAs(WallpaperTarget.lock);
      await c.save();
      await c.share();
      await c.retryPicture();
      expect(setter.calls, hasLength(1));
      expect(canned.saves, 0);
      expect(canned.shares, 0);
      expect(fetch.forgotten, isEmpty);
      expect(c.busy.value, WallpaperBusy.setting);
      expect((marker()! as Map)['target'], 'home');

      setter.gate!.complete();
      await setting;
      expect(c.status.value, 'Wallpaper set on your home screen.');
      expect(written, hasLength(1));
    });

    // Android 12 and later re-theme after the call has answered, and that
    // can restart the app: the marker has to outlive the answer for a while.
    test(
        'Android answers true: the marker stays until the wait is over, '
        'then goes', () async {
      final wait = Completer<void>();
      var waits = 0;
      final c = make(wallpaperFixture(1), setter: setter, box: box, settle: () {
        waits++;
        return wait.future;
      });
      await _until(() => c.picture.value != null, 'the picture');

      await c.setAs(WallpaperTarget.home);
      expect(c.status.value, 'Wallpaper set on your home screen.');
      expect(c.busy.value, WallpaperBusy.none);
      expect(waits, 1);
      // A restart now finds it and says the wallpaper was set.
      expect((marker()! as Map)['target'], 'home');
      await pumpEventQueue();
      expect((marker()! as Map)['target'], 'home');

      wait.complete();
      await pumpEventQueue();
      expect(marker(), isNull);
    });

    test('the page closed during the wait: the marker still goes', () async {
      final wait = Completer<void>();
      final c = make(wallpaperFixture(1),
          setter: setter, box: box, settle: () => wait.future);
      await _until(() => c.picture.value != null, 'the picture');
      await c.setAs(WallpaperTarget.lock);
      c.onDelete();
      expect(marker(), isNotNull);

      wait.complete();
      await pumpEventQueue();
      expect(marker(), isNull);
    });

    test(
        'a second set during the first one’s wait: the first wait ending '
        'leaves the second marker alone', () async {
      final waits = <Completer<void>>[];
      final c = make(wallpaperFixture(1), setter: setter, box: box, settle: () {
        waits.add(Completer<void>());
        return waits.last.future;
      });
      await _until(() => c.picture.value != null, 'the picture');
      await c.setAs(WallpaperTarget.home);
      // The clock has to move for the two markers to differ.
      await Future<void>.delayed(const Duration(milliseconds: 3));
      await c.setAs(WallpaperTarget.lock);
      expect(waits, hasLength(2));
      expect((marker()! as Map)['target'], 'lock');

      waits.first.complete();
      await pumpEventQueue();
      expect((marker()! as Map)['target'], 'lock');

      waits.last.complete();
      await pumpEventQueue();
      expect(marker(), isNull);
    });

    test('Android answers false, or throws: no wait, the marker goes at once',
        () async {
      var waits = 0;
      final c = make(wallpaperFixture(1), setter: setter, box: box, settle: () {
        waits++;
        return Completer<void>().future;
      });
      await _until(() => c.picture.value != null, 'the picture');

      setter.result = false;
      await c.setAs(WallpaperTarget.home);
      expect(marker(), isNull);

      setter.error = StateError('channel');
      await c.setAs(WallpaperTarget.home);
      expect(marker(), isNull);
      expect(waits, 0);
      expect(written, hasLength(2));
    });

    test(
        'the page closed while Android works: the marker goes when the call '
        'returns, and the file is let go then', () async {
      setter.gate = Completer<void>();
      final c = make(wallpaperFixture(1), setter: setter, box: box);
      await _until(() => c.picture.value != null, 'the picture');
      final setting = c.setAs(WallpaperTarget.both);
      await _until(() => setter.calls.isNotEmpty, 'the channel call');

      c.onDelete();
      expect(fetch.released, isEmpty);
      expect(marker(), isNotNull);

      setter.gate!.complete();
      await setting;
      expect(marker(), isNull);
      expect(fetch.released, [_full1]);
    });

    test('with no box of its own the marker is in the app’s default box',
        () async {
      // The page in the app builds its controller with no box.
      final app = await tempBox('GetStorage');
      expect(identical(app, GetStorage()), isTrue);
      setter.gate = Completer<void>();
      final c = make(wallpaperFixture(1), setter: setter);
      await _until(() => c.picture.value != null, 'the picture');

      final setting = c.setAs(WallpaperTarget.lock);
      await _until(() => setter.calls.isNotEmpty, 'the channel call');
      expect(
          (app.read<dynamic>(WallpaperSetMarker.key) as Map)['target'], 'lock');
      expect(marker(), isNull);

      setter.gate!.complete();
      await setting;
      expect(app.hasData(WallpaperSetMarker.key), isFalse);
    });
  });

  // A download that nobody waits for must not go on behind the next page,
  // and a file no page holds is one the cache may drop.
  group('closing the page', () {
    test('while its picture downloads: the download is let go', () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1));
      await pumpEventQueue();
      expect(fetch.log, [_full1]);
      expect(fetch.released, isEmpty);

      c.onDelete();
      expect(fetch.released, [_full1]);

      fetch.gate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fetch.released, [_full1]);
      expect(c.picture.value, isNull);
    });

    test('with its picture loaded and saved: the one file is let go once',
        () async {
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      await c.save();
      expect(fetch.released, isEmpty);

      c.onDelete();
      expect(fetch.released, [_full1]);
    });

    test('with a preview file and the original: both are let go', () async {
      final c = make(wallpaperFixture(1, previewUrl: _preview1));
      await _until(() => c.picture.value != null, 'the picture');
      await c.save();

      c.onDelete();
      expect(fetch.released, unorderedEquals([_preview1, _full1]));
    });

    test('while a Save is copying: the file is kept until the save has ended',
        () async {
      putGate = Completer<void>();
      final c = make(wallpaperFixture(1));
      await _until(() => c.picture.value != null, 'the picture');
      final saving = c.save();
      await _until(() => put.isNotEmpty, 'the gallery call');

      c.onDelete();
      expect(fetch.released, isEmpty);

      putGate!.complete();
      await saving;
      expect(fetch.released, [_full1]);
      expect(copiesLeft(), isEmpty);
    });

    test(
        'while a Save waits for the download: it goes on to the gallery, '
        'and is let go after', () async {
      fetch.gate = Completer<void>();
      final c = make(wallpaperFixture(1));
      await pumpEventQueue();
      final saving = c.save();
      await pumpEventQueue();

      c.onDelete();
      expect(fetch.released, isEmpty);

      fetch.gate!.complete();
      await saving;
      expect(put, hasLength(1));
      expect(fetch.log, [_full1]);
      expect(fetch.released, [_full1]);
    });

    test('a download that failed left nothing to let go', () async {
      fetch.fail = true;
      final c = make(wallpaperFixture(1));
      await _until(() => c.pictureFailed.value, 'the failure');
      c.onDelete();
      expect(fetch.released, isEmpty);
    });

    test('a live preview that downloaded nothing lets nothing go', () async {
      final c = make(wallpaperFixture(4, video: true));
      await pumpEventQueue();
      c.onDelete();
      expect(fetch.released, isEmpty);
    });
  });

  group('caption priority', () {
    late WallpaperPreviewController image;
    late WallpaperPreviewController live;

    setUp(() {
      image =
          make(wallpaperFixture(1), files: _CannedFiles(fetch), start: false);
      live = make(wallpaperFixture(4, video: true),
          files: _CannedFiles(fetch), start: false);
    });

    test('a loaded image with nothing to say has no caption', () {
      expect(image.caption, isNull);
    });

    test('a live wallpaper with nothing else to say carries the hint', () {
      expect(live.caption, _liveHint);
    });

    test('an action waiting for the file beats everything', () {
      image.busy.value = WallpaperBusy.saving;
      image.fetching.value = true;
      image.status.value = 'a result';
      image.pictureFailed.value = true;
      expect(image.caption, 'Downloading…');
      image.progress.value = 0.42;
      expect(image.caption, 'Downloading… 42%');

      live.busy.value = WallpaperBusy.sharing;
      live.fetching.value = true;
      live.videoFailed.value = true;
      expect(live.caption, 'Downloading…');
    });

    test('an action whose file is on hand shows no download line', () {
      image.busy.value = WallpaperBusy.saving;
      expect(image.caption, isNull);
      live.busy.value = WallpaperBusy.saving;
      expect(live.caption, _liveHint);
    });

    test('a result beats the loading line', () {
      image.status.value = _saved;
      image.fetching.value = true;
      image.progress.value = 0.42;
      expect(image.caption, _saved);
      image.status.value = null;
      expect(image.caption, 'Loading full quality… 42%');
      image.progress.value = null;
      expect(image.caption, 'Loading full quality…');
    });

    test('the loading line beats the failed picture', () {
      image.pictureFailed.value = true;
      expect(image.caption, _pictureFailed);
      image.fetching.value = true;
      expect(image.caption, 'Loading full quality…');
    });

    test('a result beats the failed picture and the too-large line', () {
      image.pictureFailed.value = true;
      image.status.value = _saved;
      expect(image.caption, _saved);
      image
        ..pictureFailed.value = false
        ..tooLarge.value = true;
      expect(image.caption, _saved);
      image.status.value = null;
      expect(image.caption, _tooLarge);
    });

    test(
        'the failed picture beats the player that cannot start, which beats '
        'the hint', () {
      live.videoFailed.value = true;
      expect(live.caption, _cantPlay);
      live.pictureFailed.value = true;
      expect(live.caption, _pictureFailed);
      live
        ..pictureFailed.value = false
        ..videoFailed.value = false;
      expect(live.caption, _liveHint);
    });

    test('a result beats the hint', () {
      live.status.value = _saved;
      expect(live.caption, _saved);
    });
  });

  group('chrome, mute, source and hide', () {
    test('toggleChrome flips chromeVisible', () {
      final c =
          make(wallpaperFixture(1), files: _CannedFiles(fetch), start: false);
      expect(c.chromeVisible.value, isTrue);
      c.toggleChrome();
      expect(c.chromeVisible.value, isFalse);
      c.toggleChrome();
      expect(c.chromeVisible.value, isTrue);
    });

    test('toggleMute with no player only flips the flag', () {
      final c =
          make(wallpaperFixture(1), files: _CannedFiles(fetch), start: false);
      c.toggleMute();
      expect(c.muted.value, isFalse);
    });

    test('openSource opens the page the wallpaper came from', () {
      make(wallpaperFixture(1), files: _CannedFiles(fetch), start: false)
          .openSource();
      expect(launched, ['https://wallhaven.cc/w/ab0001']);
      make(wallpaperFixture(2, pinterest: true),
              files: _CannedFiles(fetch), start: false)
          .openSource();
      expect(
          launched.last, 'https://www.pinterest.com/pin/617837642705320002/');
    });

    test('openSource with no known source opens nothing and does not throw',
        () {
      make(
              const Wallpaper(
                  id: 'x',
                  title: '',
                  fileUrl: 'https://x.test/a.jpg',
                  sourceId: 'who-knows'),
              files: _CannedFiles(fetch),
              start: false)
          .openSource();
      expect(launched, isEmpty);
    });

    test('hide with no grid registered does not throw', () {
      final c =
          make(wallpaperFixture(1), files: _CannedFiles(fetch), start: false);
      expect(Get.isRegistered<WallpapersController>(), isFalse);
      c.hide();
    });
  });

  group('the page', () {
    /// Pumps the preview of [w] in a [size] window. Images are the 1×1 PNG
    /// from memory unless the test chose its own first.
    Future<WallpaperPreviewController> pumpPreview(
      WidgetTester tester, {
      Wallpaper? w,
      Size size = const Size(400, 800),
      double textScale = 1,
      bool chooseImages = true,
      EdgeInsets viewPadding = EdgeInsets.zero,
      WallpaperSetter? setter,
      GetStorage? box,
      // Null is the app's own wait after a wallpaper is set.
      Future<void> Function()? settle = _atOnce,
    }) async {
      if (chooseImages) useFakeImages();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = WallpaperPreviewController(
        wallpaper: w ?? wallpaperFixture(1),
        files: realFiles(),
        launch: (url) async {
          launched.add(url);
          return true;
        },
        // With none given, a device that cannot set wallpapers.
        setter: setter ?? _FakeSetter(supported: false),
        box: box,
        settle: settle,
      );
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: viewPadding,
            viewPadding: viewPadding,
          ),
          child: child!,
        ),
        home: WallpaperPreviewView(controller: c),
      ));
      await tester.pump();
      return c;
    }

    Future<void> loaded(WidgetTester tester, WallpaperPreviewController c) =>
        _waitFor(tester, () => c.picture.value != null, 'the picture');

    Future<void> idle(
            WidgetTester tester, WallpaperPreviewController c, String what) =>
        _waitFor(tester, () => c.busy.value == WallpaperBusy.none, what);

    Future<void> closePage(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await tester.pump();
    }

    Future<void> openMore(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    /// The preview pushed over a page that stands in for the grid.
    Future<WallpaperPreviewController> pushPreview(
        WidgetTester tester, Wallpaper w) async {
      useFakeImages();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: const Scaffold(body: Text('the grid')),
      ));
      await tester.pump();
      final c = WallpaperPreviewController(wallpaper: w, files: realFiles());
      Get.to<void>(() => WallpaperPreviewView(controller: c));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(WallpaperPreviewView), findsOneWidget);
      return c;
    }

    /// The black box a picture that is shown whole is drawn on.
    Finder blackUnder(Finder picture) => find.descendant(
        of: picture,
        matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == Colors.black));

    // Every other page test hands the page a controller that was given its
    // wallpaper. The app does neither: the grid pushes the route with the
    // wallpaper as its argument, and the page makes its own controller.
    testWidgets(
        'opened as the grid opens it: the registered route, with the '
        'wallpaper as its argument', (tester) async {
      useFakeImages();
      platform.autoInitDuration = const Duration(seconds: 10);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = wallpaperFixture(4, video: true);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/', page: () => const Scaffold(body: Text('the grid'))),
          ...AppPages.routes.where((p) => p.name == Routes.WALLPAPER_PREVIEW),
        ],
      ));
      await tester.pump();

      unawaited(Get.toNamed<void>(Routes.WALLPAPER_PREVIEW, arguments: w));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump();

      // A live wallpaper downloads nothing, so the page's own files object
      // (the real one) is never asked for anything.
      expect(find.byType(WallpaperPreviewView), findsOneWidget);
      expect(platform.created, hasLength(1));
      expect(platform.created.single.uri, w.hlsUrl);
      expect(tester.widget<ContentImage>(_poster).url, w.posterUrl);
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(_primary(tester).label, 'Save video');
      expect(_primary(tester).onPressed, isNotNull);
      expect(_secondary(tester).onPressed, isNotNull);
      expect(_captionText(tester), _liveHint);
      // A page with no wallpaper pops itself. This one stays.
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(WallpaperPreviewView), findsOneWidget);

      final id = platform.lastId;
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(WallpaperPreviewView), findsNothing);
      expect(find.text('the grid'), findsOneWidget);
      await _waitFor(
          tester, () => platform.disposed.contains(id), 'the disposal');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'an image with the wallpaper as the route’s argument: its original '
        'is fetched, and let go when the page is left', (tester) async {
      useFakeImages();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: const Scaffold(body: Text('the grid')),
      ));
      await tester.pump();

      WallpaperPreviewController? made;
      unawaited(Get.to<void>(
        // No wallpaper is given here: it comes from the route.
        () => WallpaperPreviewView(
            controller: made ??=
                WallpaperPreviewController(files: realFiles())),
        arguments: wallpaperFixture(1),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final c = made!;
      expect(c.wallpaper.id, 'w1');
      expect(c.isUsable, isTrue);
      await loaded(tester, c);
      expect(fetch.log, [_full1]);
      expect(tester.widget<ContentImage>(_thumb).url, _thumb1);
      expect(_picture, findsOneWidget);
      expect(fetch.released, isEmpty);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('the grid'), findsOneWidget);
      expect(c.isClosed, isTrue);
      expect(fetch.released, [_full1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'at once: the grid’s thumbnail, a progress line, the loading '
        'caption, and both buttons', (tester) async {
      fetch.gate = Completer<void>();
      final c = await pumpPreview(tester);

      final thumb = tester.widget<ContentImage>(_thumb);
      expect(thumb.url, _thumb1);
      expect(thumb.cacheWidth, 480);
      expect(thumb.cacheHeight, isNull);
      expect(thumb.cache, ContentCache.wallpapers);
      expect(thumb.fit, BoxFit.cover);
      expect(tester.getSize(_thumb), const Size(400, 800));
      expect(_picture, findsNothing);

      final line = tester.widget<LinearProgressIndicator>(_progress);
      expect(line.value, isNull);
      expect(line.minHeight, 2);
      expect(line.color, KiroTokens.primary);
      expect(line.backgroundColor, KiroTokens.outlineVariant);
      // Across the panel, on its top edge.
      expect(tester.getSize(_progress), const Size(400, 2));
      expect(tester.getTopLeft(_progress).dy,
          closeTo(tester.getTopLeft(_panel).dy, 1.01));
      expect(_captionText(tester), _loading);
      expect(tester.widget<Text>(_caption).style, kKiroCaption);

      fetch.report(0.42);
      await tester.pump();
      expect(tester.widget<LinearProgressIndicator>(_progress).value, 0.42);
      expect(_captionText(tester), 'Loading full quality… 42%');

      expect(_primary(tester).label, 'Save');
      expect(_primary(tester).icon, Icons.download_rounded);
      expect(_primary(tester).onPressed, isNotNull);
      expect(_primary(tester).loading, isFalse);
      expect(_secondary(tester).label, 'Share');
      expect(_secondary(tester).icon, Icons.share_rounded);
      expect(_secondary(tester).onPressed, isNotNull);
      expect(_secondary(tester).loading, isFalse);
      expect(c.fetching.value, isTrue);
      expect(_retry, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'when the download ends: the picture from the cache file, bounded at '
        '2400, over the thumbnail', (tester) async {
      fetch.gate = Completer<void>();
      final c = await pumpPreview(tester);
      expect(_picture, findsNothing);

      fetch.gate!.complete();
      await loaded(tester, c);

      final picture = tester.widget<Image>(_picture);
      final provider = picture.image;
      expect(provider, isA<ResizeImage>());
      provider as ResizeImage;
      expect(provider.width, 2400);
      expect(provider.height, 2400);
      expect(provider.policy, ResizeImagePolicy.fit);
      expect(picture.fit, BoxFit.cover);
      expect(picture.gaplessPlayback, isTrue);
      expect(tester.getSize(_picture), const Size(400, 800));

      expect(_progress, findsNothing);
      expect(_caption, findsNothing);
      // The thumbnail is still there, under the picture.
      final order = [
        for (final e in find
            .byWidgetPredicate((w) =>
                w.key == const ValueKey('wallpaper-thumb') ||
                w.key == const ValueKey('wallpaper-picture'))
            .evaluate())
          e.widget.key
      ];
      expect(order, const [
        ValueKey('wallpaper-thumb'),
        ValueKey('wallpaper-picture'),
      ]);

      expect(fetch.log, [_full1]);
      for (final image
          in tester.widgetList<ContentImage>(find.byType(ContentImage))) {
        expect(image.url, isNot(wallpaperFixture(1).fileUrl));
        expect(image.url, isNot(contains('/_next/image')));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the picture’s provider is kept across rebuilds',
        (tester) async {
      final c = await pumpPreview(tester);
      await loaded(tester, c);
      final before = tester.widget<Image>(_picture).image;

      c.toggleChrome();
      await tester.pump();
      c.status.value = 'something';
      await tester.pump();
      expect(_captionText(tester), 'something');

      expect(identical(tester.widget<Image>(_picture).image, before), isTrue);
    });

    testWidgets('a Pinterest picture: the 474x thumbnail, then the 736x file',
        (tester) async {
      final c =
          await pumpPreview(tester, w: wallpaperFixture(2, pinterest: true));
      expect(tester.widget<ContentImage>(_thumb).url,
          'https://i.pinimg.com/474x/aa/bb/cc/pin2.jpg');
      await loaded(tester, c);
      expect(fetch.log, ['https://i.pinimg.com/736x/aa/bb/cc/pin2.jpg']);
    });

    testWidgets('Save after the picture has loaded is the same download',
        (tester) async {
      final c = await pumpPreview(tester);
      await loaded(tester, c);

      await tester.tap(find.text('Save'));
      await tester.pump();
      // The file is on hand: the spinner is enough, no download line.
      expect(_caption, findsNothing);
      await idle(tester, c, 'Save');

      expect(put, hasLength(1));
      expect(put.single.bytes, kOnePixelPng);
      expect(fetch.log, [_full1]);
      expect(_captionText(tester), _saved);
      expect(copiesLeft(), isEmpty);
    });

    testWidgets('Save while the picture is loading waits for that download',
        (tester) async {
      fetch.gate = Completer<void>();
      final c = await pumpPreview(tester);
      expect(_captionText(tester), _loading);

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump();
      expect(_captionText(tester), _downloading);
      fetch.report(0.42);
      await tester.pump();
      expect(_captionText(tester), 'Downloading… 42%');
      expect(tester.widget<LinearProgressIndicator>(_progress).value, 0.42);
      expect(fetch.log, [_full1]);
      expect(put, isEmpty);

      fetch.gate!.complete();
      await idle(tester, c, 'Save');
      expect(put, hasLength(1));
      expect(fetch.log, [_full1]);
      expect(_captionText(tester), _saved);
      await loaded(tester, c);
      expect(_picture, findsOneWidget);
    });

    testWidgets('a window wider than tall: contain, on black', (tester) async {
      final c = await pumpPreview(tester, size: const Size(1000, 600));
      await loaded(tester, c);

      expect(tester.widget<ContentImage>(_thumb).fit, BoxFit.contain);
      expect(tester.widget<Image>(_picture).fit, BoxFit.contain);
      expect(_scaffold(tester).backgroundColor, Colors.black);
      // What is beside a picture shown whole is black: the thumbnail's own
      // box, which is all there is until the picture comes...
      expect(tester.widget<ContentImage>(_thumb).background, Colors.black);
      // ...and a black box under the picture, the size of the window. The
      // thumbnail is a 16:9 crop; without the box it would show beside a
      // tall picture and above and below a wide one.
      final black = blackUnder(_picture);
      expect(black, findsOneWidget);
      expect(tester.getRect(black), const Rect.fromLTWH(0, 0, 1000, 600));
      expect(tester.getRect(black), tester.getRect(_thumb));
      expect(find.descendant(of: black, matching: find.byType(RawImage)),
          findsOneWidget);
      // The box fades in with the picture: until then the thumbnail shows.
      expect(
          find.ancestor(
              of: black,
              matching: find.descendant(
                  of: _picture, matching: find.byType(AnimatedOpacity))),
          findsOneWidget);
      // The panel's content is capped and centred.
      expect(tester.getSize(_actions).width, 720);
      expect(tester.getSize(_panel).width, 1000);
      expect(tester.getCenter(_actions).dx, 500);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a portrait window: cover, and the row is the window less its '
        'gutters', (tester) async {
      final c = await pumpPreview(tester);
      await loaded(tester, c);
      expect(_scaffold(tester).backgroundColor, Colors.black);
      expect(tester.widget<ContentImage>(_thumb).fit, BoxFit.cover);
      expect(tester.widget<Image>(_picture).fit, BoxFit.cover);
      // A picture that fills the window needs nothing under it.
      expect(tester.widget<ContentImage>(_thumb).background,
          KiroTokens.surfaceContainer);
      expect(blackUnder(_picture), findsNothing);
      expect(tester.getSize(_actions).width, 400 - 32);
    });

    testWidgets(
        'a download that fails: the thumbnail stays, Retry, and the buttons '
        'still work', (tester) async {
      fetch.fail = true;
      final c = await pumpPreview(tester);
      await _waitFor(tester, () => c.pictureFailed.value, 'the failure');

      expect(_picture, findsNothing);
      expect(_thumb, findsOneWidget);
      expect(_progress, findsNothing);
      expect(_captionText(tester), _pictureFailed);
      expect(_retry, findsOneWidget);
      final style = tester.widget<TextButton>(_retry).style!;
      expect(style.foregroundColor!.resolve(<WidgetState>{}),
          KiroTokens.onSurface);
      expect(tester.getSize(_retry).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(_retry).width, greaterThanOrEqualTo(48));
      // At the end of the caption's row.
      expect(tester.getTopLeft(_retry).dx,
          greaterThan(tester.getTopLeft(_caption).dx));
      expect(tester.getCenter(_retry).dy,
          closeTo(tester.getCenter(_caption).dy, 0.5));
      expect(_primary(tester).onPressed, isNotNull);
      expect(_secondary(tester).onPressed, isNotNull);

      fetch.fail = false;
      await tester.tap(_retry);
      await loaded(tester, c);

      expect(fetch.forgotten, [_full1]);
      expect(fetch.log, [_full1, _full1]);
      expect(_picture, findsOneWidget);
      expect(_caption, findsNothing);
      expect(_retry, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a file that will not decode: the same caption and Retry, the '
        'thumbnail still showing', (tester) async {
      useBrokenImages(network: false);
      ContentImage.debugProvider = (_) => MemoryImage(kOnePixelPng);
      final c = await pumpPreview(tester, chooseImages: false);
      await _waitFor(tester, () => c.pictureFailed.value, 'the failure');

      expect(fetch.log, [_full1]);
      expect(_picture, findsNothing);
      expect(_thumb, findsOneWidget);
      // The thumbnail itself is fine: no broken-image glyph anywhere.
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
      expect(_captionText(tester), _pictureFailed);
      expect(_retry, findsOneWidget);
      expect(_primary(tester).onPressed, isNotNull);
      expect(_secondary(tester).onPressed, isNotNull);

      // Retry drops the damaged file and asks for a new one.
      ContentImage.debugFileProvider = (_) => MemoryImage(kOnePixelPng);
      await tester.tap(_retry);
      await loaded(tester, c);
      // Dropped when it would not decode, and again (to no effect) by Retry.
      expect(fetch.forgotten, [_full1, _full1]);
      expect(fetch.log, [_full1, _full1]);
      expect(_picture, findsOneWidget);
      expect(_retry, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a file that will not decode in a window wider than tall: no black '
        'box is left over the thumbnail', (tester) async {
      useBrokenImages(network: false);
      ContentImage.debugProvider = (_) => MemoryImage(kOnePixelPng);
      final c = await pumpPreview(tester,
          chooseImages: false, size: const Size(1000, 600));
      await _waitFor(tester, () => c.pictureFailed.value, 'the failure');
      expect(_thumb, findsOneWidget);
      expect(_picture, findsNothing);
      expect(_captionText(tester), _pictureFailed);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a PNG above 24 megapixels is never decoded: the thumbnail stays and '
        'the panel says why', (tester) async {
      useFakeImages();
      var asked = 0;
      ContentImage.debugFileProvider = (_) {
        asked++;
        return MemoryImage(kOnePixelPng);
      };
      fetch.bytes = pngHeader(10335, 4134);
      final c = await pumpPreview(tester, chooseImages: false);
      await _waitFor(tester, () => c.tooLarge.value, 'the size check');

      expect(_captionText(tester), _tooLarge);
      expect(_picture, findsNothing);
      expect(_thumb, findsOneWidget);
      expect(_progress, findsNothing);
      expect(_retry, findsNothing);
      expect(_primary(tester).label, 'Save');
      expect(_primary(tester).onPressed, isNotNull);
      expect(_secondary(tester).onPressed, isNotNull);

      // Save still uses the full picture, from the same download.
      await tester.tap(find.text('Save'));
      await tester.pump();
      await idle(tester, c, 'Save');
      expect(put.single.bytes, pngHeader(10335, 4134));
      expect(fetch.log, [_full1]);
      expect(_captionText(tester), _saved);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(_captionText(tester), _tooLarge);

      await closePage(tester);
      expect(asked, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'closing the page evicts the big picture and keeps the '
        'thumbnail', (tester) async {
      final decoded =
          (await tester.runAsync(() => createTestImage(width: 4, height: 4)))!;
      useFakeImages();
      ContentImage.debugProvider = (_) => _Ready(decoded, 'thumb');
      ContentImage.debugFileProvider = (_) => _Ready(decoded, 'file');
      addTearDown(() {
        imageCache.clear();
        imageCache.clearLiveImages();
      });
      final c = await pumpPreview(tester, chooseImages: false);
      await loaded(tester, c);
      await tester.pump(const Duration(milliseconds: 200));
      final file = c.picture.value!;

      ImageProvider big() => ContentImage.fileProviderFor(file, longSide: 2400);
      ImageProvider small() =>
          ContentImage.providerFor(_thumb1, ContentCache.wallpapers,
              cacheWidth: 480);
      expect(_keptAlive(big()), isTrue);
      expect(_keptAlive(small()), isTrue);

      await closePage(tester);

      expect(_keptAlive(big()), isFalse);
      expect(_keptAlive(small()), isTrue);
    });

    testWidgets('the picture fades in over the thumbnail in 150 ms',
        (tester) async {
      final decoded =
          (await tester.runAsync(() => createTestImage(width: 4, height: 4)))!;
      useFakeImages();
      final frame = Completer<ImageInfo>();
      ContentImage.debugFileProvider = (_) => _Later(frame.future);
      addTearDown(() {
        imageCache.clear();
        imageCache.clearLiveImages();
      });
      final c = await pumpPreview(tester, chooseImages: false);
      await loaded(tester, c);

      final raw =
          find.descendant(of: _picture, matching: find.byType(RawImage));
      expect(raw, findsOneWidget);
      AnimatedOpacity fade() => tester.widget<AnimatedOpacity>(
          find.ancestor(of: raw, matching: find.byType(AnimatedOpacity)).first);
      expect(fade().opacity, 0);
      expect(fade().duration, const Duration(milliseconds: 150));

      frame.complete(ImageInfo(image: decoded.clone()));
      await tester.pump();
      await tester.pump();
      expect(fade().opacity, 1);
      expect(tester.widget<RawImage>(raw).image, isNotNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });

    group('live', () {
      testWidgets(
          'the poster under one muted player; nothing downloaded until Save '
          'video', (tester) async {
        platform.autoInitDuration = const Duration(seconds: 10);
        final w = wallpaperFixture(4, video: true);
        final c = await pumpPreview(tester, w: w);
        await tester.pump();
        await tester.pump();

        expect(find.byType(ContentImage), findsOneWidget);
        final poster = tester.widget<ContentImage>(_poster);
        expect(poster.url, w.posterUrl);
        expect(poster.cacheHeight, 800);
        expect(poster.cacheWidth, isNull);
        expect(poster.cache, ContentCache.wallpapers);
        expect(poster.fit, BoxFit.cover);
        expect(_thumb, findsNothing);
        expect(_picture, findsNothing);
        expect(_progress, findsNothing);

        expect(platform.created, hasLength(1));
        expect(platform.created.single.uri, w.hlsUrl);
        expect(c.video.value, isNotNull);
        expect(find.byType(VideoPlayer), findsOneWidget);
        final fitted = tester.widget<FittedBox>(_player);
        expect(fitted.fit, BoxFit.cover);
        expect(fitted.clipBehavior, Clip.hardEdge);
        // The player is laid out at the video's own size and scaled.
        final box = tester.widget<SizedBox>(find
            .ancestor(
                of: find.byType(VideoPlayer), matching: find.byType(SizedBox))
            .first);
        expect(box.width, 1920);
        expect(box.height, 1080);
        expect(tester.getSize(_player), const Size(400, 800));

        expect(fetch.log, isEmpty);
        expect(_primary(tester).label, 'Save video');
        expect(_primary(tester).icon, Icons.download_rounded);
        expect(_primary(tester).onPressed, isNotNull);
        expect(_secondary(tester).label, 'Share');
        expect(_captionText(tester), _liveHint);
        expect(_retry, findsNothing);

        await tester.tap(find.text('Save video'));
        await tester.pump();
        await idle(tester, c, 'Save video');
        expect(fetch.log, [w.fileUrl]);
        expect(put.single.video, isTrue);
        expect(_captionText(tester), _saved);

        final id = platform.lastId;
        await closePage(tester);
        expect(platform.disposed, contains(id));
        expect(platform.created, hasLength(1));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the three top buttons: 48×48 each, Mute and More 4 apart',
          (tester) async {
        platform.autoInitDuration = const Duration(seconds: 10);
        final c =
            await pumpPreview(tester, w: wallpaperFixture(4, video: true));
        await tester.pump();
        await tester.pump();

        final buttons = tester
            .widgetList<OverlayIconButton>(find.byType(OverlayIconButton))
            .toList();
        expect(
            [for (final b in buttons) b.tooltip], ['Back', 'Unmute', 'More']);
        expect([
          for (final b in buttons) b.icon
        ], [
          Icons.arrow_back_rounded,
          Icons.volume_off_rounded,
          Icons.more_vert_rounded,
        ]);
        final back = tester.getRect(_overlay(Icons.arrow_back_rounded));
        final mute = tester.getRect(_overlay(Icons.volume_off_rounded));
        final more = tester.getRect(_overlay(Icons.more_vert_rounded));
        for (final rect in [back, mute, more]) {
          expect(rect.size, const Size(48, 48));
        }
        expect(back.topLeft, const Offset(4, 4));
        expect(more.right, 400 - 4);
        expect(more.left - mute.right, 4);
        expect(mute.top, 4);

        await tester.tap(find.byTooltip('Unmute'));
        await tester.pump();
        await tester.pump();
        expect(c.muted.value, isFalse);
        expect(
            tester
                .widget<OverlayIconButton>(_overlay(Icons.volume_up_rounded))
                .tooltip,
            'Mute');
        expect(find.byTooltip('Unmute'), findsNothing);
        await closePage(tester);
      });

      testWidgets('closing a live preview evicts its poster', (tester) async {
        final decoded = (await tester
            .runAsync(() => createTestImage(width: 4, height: 4)))!;
        useFakeImages();
        ContentImage.debugProvider = (_) => _Ready(decoded, 'poster');
        addTearDown(() {
          imageCache.clear();
          imageCache.clearLiveImages();
        });
        platform.autoInitDuration = const Duration(seconds: 10);
        final w = wallpaperFixture(4, video: true);
        await pumpPreview(tester, w: w, chooseImages: false);
        await tester.pump();

        ImageProvider poster() =>
            ContentImage.providerFor(w.posterUrl, ContentCache.wallpapers,
                cacheHeight: 800);
        expect(_keptAlive(poster()), isTrue);

        await closePage(tester);
        expect(_keptAlive(poster()), isFalse);
      });

      testWidgets('with no poster: the plain box, and the player still starts',
          (tester) async {
        platform.autoInitDuration = const Duration(seconds: 10);
        final c = await pumpPreview(tester,
            w: wallpaperFixture(4, video: true, poster: false));
        await tester.pump();
        await tester.pump();

        expect(tester.widget<ContentImage>(_poster).url, '');
        expect(c.video.value, isNotNull);
        expect(find.byType(VideoPlayer), findsOneWidget);
        expect(platform.created, hasLength(1));
        await closePage(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'a player that cannot start: the poster stays, no Mute, and the '
          'panel says so', (tester) async {
        final w = wallpaperFixture(4, video: true);
        final c = await pumpPreview(tester, w: w);
        await tester.pump();
        platform.emitError(platform.lastId);
        await tester.pump();
        await tester.pump();

        expect(c.videoFailed.value, isTrue);
        expect(_captionText(tester), _cantPlay);
        expect(find.byType(VideoPlayer), findsNothing);
        expect(tester.widget<ContentImage>(_poster).url, w.posterUrl);
        expect(find.byTooltip('Unmute'), findsNothing);
        expect(find.byTooltip('Mute'), findsNothing);
        expect(find.byType(OverlayIconButton), findsNWidgets(2));
        expect(_retry, findsNothing);
        expect(_primary(tester).onPressed, isNotNull);
        expect(_secondary(tester).onPressed, isNotNull);
        await closePage(tester);
      });

      testWidgets('in a landscape window the poster and the player are contain',
          (tester) async {
        platform.autoInitDuration = const Duration(seconds: 10);
        await pumpPreview(tester,
            w: wallpaperFixture(4, video: true), size: const Size(1000, 600));
        await tester.pump();
        await tester.pump();
        expect(tester.widget<ContentImage>(_poster).fit, BoxFit.contain);
        // 600 dp is below the poster bound's floor.
        expect(tester.widget<ContentImage>(_poster).cacheHeight, 800);
        expect(tester.widget<FittedBox>(_player).fit, BoxFit.contain);
        // On black: the poster's own box, and a box under the player so a
        // poster of another shape does not show beside the video.
        expect(tester.widget<ContentImage>(_poster).background, Colors.black);
        final under =
            find.ancestor(of: _player, matching: find.byType(ColoredBox)).first;
        expect(tester.widget<ColoredBox>(under).color, Colors.black);
        expect(tester.getRect(under), const Rect.fromLTWH(0, 0, 1000, 600));
        await closePage(tester);
      });
    });

    group('set as wallpaper', () {
      late _FakeSetter setter;

      setUp(() => setter = _FakeSetter());

      final setButton =
          find.widgetWithText(KiroPrimaryButton, 'Set as wallpaper');
      final saveButton = find.widgetWithText(KiroSecondaryButton, 'Save');
      final shareButton = find.widgetWithText(KiroSecondaryButton, 'Share');
      final notice = find
          .byWidgetPredicate((w) => w.runtimeType.toString() == '_NoticeView');

      Future<GetStorage> setBox(WidgetTester tester) async =>
          (await tester.runAsync(() => tempBox('wallpaper_preview_set_page')))!;

      Future<void> openSheet(WidgetTester tester) async {
        await tester.tap(setButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> pick(WidgetTester tester, String row) async {
        await tester.tap(find.widgetWithText(KiroListRow, row));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      testWidgets(
          'a device that can set: Set as wallpaper, full width, above Save '
          'and Share, which are both secondary', (tester) async {
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);

        expect(setter.asked, 1);
        expect(find.byType(KiroPrimaryButton), findsOneWidget);
        expect(find.byType(KiroSecondaryButton), findsNWidgets(2));
        final set = tester.widget<KiroPrimaryButton>(setButton);
        expect(set.icon, Icons.wallpaper_rounded);
        expect(set.loading, isFalse);
        expect(set.onPressed, isNotNull);
        final save = tester.widget<KiroSecondaryButton>(saveButton);
        expect(save.icon, Icons.download_rounded);
        expect(save.loading, isFalse);
        expect(save.onPressed, isNotNull);
        final share = tester.widget<KiroSecondaryButton>(shareButton);
        expect(share.icon, Icons.share_rounded);
        expect(share.loading, isFalse);
        expect(share.onPressed, isNotNull);

        final panel = tester.getRect(_panel);
        final setRect = tester.getRect(setButton);
        final saveRect = tester.getRect(saveButton);
        final shareRect = tester.getRect(shareButton);
        expect(setRect.left, 16);
        expect(setRect.right, 400 - 16);
        expect(setRect.height, 44);
        // 12 above (no caption), 8 between the rows, 12 below.
        expect(setRect.top - panel.top, 12);
        expect(saveRect.top - setRect.bottom, 8);
        expect(panel.bottom - saveRect.bottom, 12);
        expect(panel.bottom, 800);
        expect(saveRect.left, 16);
        expect(shareRect.right, 400 - 16);
        expect(shareRect.left - saveRect.right, 8);
        expect(saveRect.width, shareRect.width);
        expect(saveRect.top, shareRect.top);
        expect(saveRect.height, 44);
        expect(shareRect.height, 44);
        expect(tester.getSize(_actions).height, 48);
        expect(_caption, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the three sit in 48 tall tap targets', (tester) async {
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);
        final setRect = tester.getRect(setButton);

        // 1 dp above Set: outside the button, inside its target.
        await tester.tapAt(setRect.topCenter - const Offset(0, 1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.widgetWithText(KiroListRow, 'Home screen'), findsOneWidget);
        // Back out: nothing was chosen.
        await tester.tapAt(const Offset(200, 100));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(KiroListRow), findsNothing);
        expect(setter.calls, isEmpty);
        expect(c.busy.value, WallpaperBusy.none);

        // 1 dp under Save.
        await tester.tapAt(
            tester.getRect(saveButton).bottomCenter + const Offset(0, 1));
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.saving);
        await idle(tester, c, 'Save');
        expect(put, hasLength(1));
      });

      testWidgets(
          'tapping it opens a sheet titled Set as wallpaper: Home screen, '
          'Lock screen, Both', (tester) async {
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);
        expect(find.text('Set as wallpaper'), findsOneWidget);

        await openSheet(tester);
        // The button, and the sheet's title.
        expect(find.text('Set as wallpaper'), findsNWidgets(2));
        expect(
            find.byWidgetPredicate((w) =>
                w is Text &&
                w.data == 'Set as wallpaper' &&
                w.style == KiroText.sectionTitle),
            findsOneWidget);
        final rows =
            tester.widgetList<KiroListRow>(find.byType(KiroListRow)).toList();
        expect(
            rows.map((r) => r.title), ['Home screen', 'Lock screen', 'Both']);
        expect(rows.map((r) => r.icon), [
          Icons.home_outlined,
          Icons.lock_outline_rounded,
          Icons.smartphone_rounded,
        ]);
        expect(rows.every((r) => r.onTap != null), isTrue);
        // Rows are 56 tall: over the 48 a tap target needs.
        expect(tester.getSize(find.byType(KiroListRow).first).height, 56);
        // Opening it asked nothing of Android.
        expect(setter.calls, isEmpty);
        expect(c.busy.value, WallpaperBusy.none);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'Lock screen: the cache file itself goes to Android, with a marker '
          'in the box while it works; the result is a line in the panel',
          (tester) async {
        setter.gate = Completer<void>();
        final box = await setBox(tester);
        final c = await pumpPreview(tester, setter: setter, box: box);
        await loaded(tester, c);

        await openSheet(tester);
        await pick(tester, 'Lock screen');
        // The sheet is gone.
        expect(find.byType(KiroListRow), findsNothing);
        await _waitFor(
            tester, () => setter.calls.isNotEmpty, 'the channel call');

        expect(setter.calls, hasLength(1));
        expect(setter.calls.single.path, fetch.returned.single.path);
        expect(setter.calls.single.target, WallpaperTarget.lock);
        // The preview's own load is the only download there has been.
        expect(fetch.log, [_full1]);
        final pending = box.read<dynamic>(WallpaperSetMarker.key);
        expect(pending, isA<Map<dynamic, dynamic>>());
        expect((pending as Map)['target'], 'lock');

        // While it runs: the spinner on Set, and all three off.
        expect(c.busy.value, WallpaperBusy.setting);
        expect(tester.widget<KiroPrimaryButton>(setButton).loading, isTrue);
        expect(tester.widget<KiroPrimaryButton>(setButton).onPressed, isNull);
        expect(
            tester.widget<KiroSecondaryButton>(saveButton).onPressed, isNull);
        expect(tester.widget<KiroSecondaryButton>(saveButton).loading, isFalse);
        expect(
            tester.widget<KiroSecondaryButton>(shareButton).onPressed, isNull);
        expect(
            tester.widget<KiroSecondaryButton>(shareButton).loading, isFalse);
        // The file was on hand: no download line.
        expect(_caption, findsNothing);
        await tester.tap(saveButton, warnIfMissed: false);
        await tester.pump();
        expect(put, isEmpty);

        setter.gate!.complete();
        await idle(tester, c, 'Set');
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        expect(_captionText(tester), _setOnLock);
        expect(find.descendant(of: _panel, matching: find.text(_setOnLock)),
            findsOneWidget);
        expect(notice, findsNothing);
        expect(tester.widget<KiroPrimaryButton>(setButton).loading, isFalse);
        expect(
            tester.widget<KiroPrimaryButton>(setButton).onPressed, isNotNull);
        expect(tester.widget<KiroSecondaryButton>(saveButton).onPressed,
            isNotNull);
        expect(tester.widget<KiroSecondaryButton>(shareButton).onPressed,
            isNotNull);

        // Nothing was downloaded, copied or deleted for it.
        expect(setter.calls, hasLength(1));
        expect(fetch.log, [_full1]);
        expect(fetch.returned.single.existsSync(), isTrue);
        expect(Directory('${temp.path}/wallpapers').existsSync(), isFalse);
        expect(put, isEmpty);
        expect(shared, isEmpty);

        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(_caption, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Home screen and Both go to Android as home and both',
          (tester) async {
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);

        await openSheet(tester);
        await pick(tester, 'Home screen');
        await _waitFor(
            tester, () => setter.calls.length == 1, 'the first call');
        await idle(tester, c, 'Set');
        expect(_captionText(tester), 'Wallpaper set on your home screen.');

        await openSheet(tester);
        await pick(tester, 'Both');
        await _waitFor(
            tester, () => setter.calls.length == 2, 'the second call');
        await idle(tester, c, 'Set');
        expect(_captionText(tester),
            'Wallpaper set on your home and lock screen.');

        expect(setter.calls.map((call) => call.target),
            [WallpaperTarget.home, WallpaperTarget.both]);
        expect(setter.calls.map((call) => call.path).toSet(),
            {fetch.returned.single.path});
        expect(fetch.log, [_full1]);
      });

      testWidgets(
          'with the picture still downloading: Set waits for that download, '
          'says Downloading…, and calls Android when the file is there',
          (tester) async {
        fetch.gate = Completer<void>();
        final box = await setBox(tester);
        final c = await pumpPreview(tester, setter: setter, box: box);
        await tester.pump();
        // The button does not wait for the picture.
        expect(setButton, findsOneWidget);
        expect(_captionText(tester), _loading);

        await openSheet(tester);
        await pick(tester, 'Lock screen');
        expect(c.busy.value, WallpaperBusy.setting);
        expect(_captionText(tester), _downloading);
        fetch.report(0.42);
        await tester.pump();
        expect(_captionText(tester), 'Downloading… 42%');
        expect(tester.widget<KiroPrimaryButton>(setButton).loading, isTrue);
        // Real time passes, and still nothing is asked of Android.
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        expect(setter.calls, isEmpty);
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        expect(fetch.log, [_full1]);

        fetch.gate!.complete();
        await idle(tester, c, 'Set');
        expect(setter.calls, hasLength(1));
        expect(setter.calls.single.path, fetch.returned.single.path);
        expect(setter.calls.single.target, WallpaperTarget.lock);
        expect(fetch.log, [_full1]);
        expect(_captionText(tester), _setOnLock);
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        await loaded(tester, c);
        expect(_picture, findsOneWidget);
      });

      testWidgets('while saving on this layout the spinner is on Save',
          (tester) async {
        putGate = Completer<void>();
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);

        await tester.tap(saveButton);
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.saving);
        expect(tester.widget<KiroSecondaryButton>(saveButton).loading, isTrue);
        expect(tester.widget<KiroPrimaryButton>(setButton).loading, isFalse);
        expect(tester.widget<KiroPrimaryButton>(setButton).onPressed, isNull);
        expect(
            tester.widget<KiroSecondaryButton>(shareButton).loading, isFalse);
        expect(
            tester.widget<KiroSecondaryButton>(shareButton).onPressed, isNull);
        await _waitFor(tester, () => put.isNotEmpty, 'the gallery');

        putGate!.complete();
        await idle(tester, c, 'Save');
        expect(tester.widget<KiroSecondaryButton>(saveButton).loading, isFalse);
        expect(
            tester.widget<KiroPrimaryButton>(setButton).onPressed, isNotNull);
        expect(_captionText(tester), _saved);
        expect(setter.calls, isEmpty);
      });

      testWidgets('while sharing on this layout the spinner is on Share',
          (tester) async {
        shareGate = Completer<void>();
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);

        await tester.tap(shareButton);
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.sharing);
        expect(tester.widget<KiroSecondaryButton>(shareButton).loading, isTrue);
        expect(tester.widget<KiroSecondaryButton>(saveButton).loading, isFalse);
        expect(
            tester.widget<KiroSecondaryButton>(saveButton).onPressed, isNull);
        expect(tester.widget<KiroPrimaryButton>(setButton).loading, isFalse);
        expect(tester.widget<KiroPrimaryButton>(setButton).onPressed, isNull);
        await _waitFor(tester, () => shared.isNotEmpty, 'the share sheet');

        shareGate!.complete();
        await idle(tester, c, 'Share');
        expect(
            tester.widget<KiroSecondaryButton>(shareButton).loading, isFalse);
      });

      testWidgets(
          'a device that cannot set: no Set as wallpaper, and Save is the '
          'primary button', (tester) async {
        setter.supported = false;
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);

        expect(setter.asked, 1);
        expect(find.text('Set as wallpaper'), findsNothing);
        expect(_primary(tester).label, 'Save');
        expect(_primary(tester).icon, Icons.download_rounded);
        expect(_secondary(tester).label, 'Share');
        expect(tester.getSize(_panel).height, 12 + 44 + 12);
      });

      testWidgets(
          'a live wallpaper on a device that can set: no Set as wallpaper',
          (tester) async {
        platform.autoInitDuration = const Duration(seconds: 10);
        await pumpPreview(tester,
            w: wallpaperFixture(4, video: true),
            setter: setter,
            box: await setBox(tester));
        await tester.pump();
        await tester.pump();

        expect(setter.asked, 0);
        expect(find.text('Set as wallpaper'), findsNothing);
        expect(_primary(tester).label, 'Save video');
        expect(_secondary(tester).label, 'Share');
        expect(_captionText(tester), _liveHint);
        await closePage(tester);
      });

      testWidgets('Android says no: the set-failed line in the panel',
          (tester) async {
        setter.result = false;
        final box = await setBox(tester);
        final c = await pumpPreview(tester, setter: setter, box: box);
        await loaded(tester, c);

        await openSheet(tester);
        await pick(tester, 'Both');
        await _waitFor(
            tester, () => setter.calls.isNotEmpty, 'the channel call');
        await idle(tester, c, 'Set');

        expect(setter.calls.single.target, WallpaperTarget.both);
        expect(_captionText(tester), _setFailed);
        expect(_retry, findsNothing);
        expect(notice, findsNothing);
        expect(c.busy.value, WallpaperBusy.none);
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        expect(
            tester.widget<KiroPrimaryButton>(setButton).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'the app’s own wait: the marker outlives the answer by ten seconds',
          (tester) async {
        final box = await setBox(tester);
        final c =
            await pumpPreview(tester, setter: setter, box: box, settle: null);
        await loaded(tester, c);

        await openSheet(tester);
        await pick(tester, 'Home screen');
        await idle(tester, c, 'Set');
        expect(_captionText(tester), 'Wallpaper set on your home screen.');
        // Android may restart the app now: the next start has to find this.
        expect((box.read<dynamic>(WallpaperSetMarker.key) as Map)['target'],
            'home');

        await tester.pump(const Duration(seconds: 9));
        expect(box.hasData(WallpaperSetMarker.key), isTrue);
        await tester.pump(const Duration(seconds: 2));
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'offline: the download-failed line, Android is never asked, and '
          'no marker is left', (tester) async {
        fetch.fail = true;
        final box = await setBox(tester);
        final c = await pumpPreview(tester, setter: setter, box: box);
        await _waitFor(tester, () => c.pictureFailed.value, 'the failure');
        expect(_captionText(tester), _pictureFailed);
        // Set stays on offer: it tries the download again itself.
        expect(
            tester.widget<KiroPrimaryButton>(setButton).onPressed, isNotNull);

        await openSheet(tester);
        await pick(tester, 'Home screen');
        await idle(tester, c, 'Set');

        expect(fetch.log, [_full1, _full1]);
        expect(_captionText(tester), _downloadFailed);
        expect(setter.calls, isEmpty);
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(_captionText(tester), _pictureFailed);
        expect(_retry, findsOneWidget);
      });

      testWidgets(
          '360 dp wide at 1.3× text: the three buttons, the longest caption '
          'and the sheet do not overflow', (tester) async {
        fetch.bytes = pngHeader(10335, 4134);
        final c = await pumpPreview(tester,
            size: const Size(360, 640),
            textScale: 1.3,
            setter: setter,
            box: await setBox(tester));
        await _waitFor(tester, () => c.tooLarge.value, 'the size check');
        expect(_captionText(tester), _tooLarge);
        expect(tester.takeException(), isNull);

        expect(tester.getRect(setButton).left, 16);
        expect(tester.getRect(setButton).right, 360 - 16);
        expect(tester.getRect(saveButton).left, 16);
        expect(tester.getRect(shareButton).right, 360 - 16);
        expect(tester.getRect(_panel).bottom, 640);

        await openSheet(tester);
        expect(find.byType(KiroListRow), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });

      testWidgets('on a tablet the three buttons are capped at 720',
          (tester) async {
        final c = await pumpPreview(tester,
            size: const Size(1000, 1400),
            setter: setter,
            box: await setBox(tester));
        await loaded(tester, c);
        final setRect = tester.getRect(setButton);
        expect(setRect.width, 720);
        expect(setRect.left, 140);
        expect(tester.getSize(_actions).width, 720);
      });

      testWidgets(
          'with the buttons hidden a tap where Set was is the '
          'picture’s', (tester) async {
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);
        final where = tester.getCenter(setButton);

        await tester.tapAt(const Offset(200, 300));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(c.chromeVisible.value, isFalse);

        await tester.tapAt(where);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(KiroListRow), findsNothing);
        expect(c.chromeVisible.value, isTrue);
        expect(setter.calls, isEmpty);
      });

      testWidgets('no ad service is registered, and nothing asked for one',
          (tester) async {
        final c = await pumpPreview(tester,
            setter: setter, box: await setBox(tester));
        await loaded(tester, c);
        await openSheet(tester);
        await pick(tester, 'Home screen');
        await _waitFor(
            tester, () => setter.calls.isNotEmpty, 'the channel call');
        await idle(tester, c, 'Set');

        expect(Get.isRegistered<AdsService>(), isFalse);
        expect(setter.calls, hasLength(1));
        expect(tester.takeException(), isNull);
      });
    });

    group('chrome', () {
      testWidgets('light status-bar icons, a scrim under them, Back and More',
          (tester) async {
        await pumpPreview(tester,
            viewPadding: const EdgeInsets.only(top: 30, bottom: 20));

        final region = find.ancestor(
            of: find.descendant(
                of: find.byType(WallpaperPreviewView),
                matching: find.byType(Scaffold)),
            matching: find.byWidgetPredicate(
                (w) => w is AnnotatedRegion<SystemUiOverlayStyle>));
        expect(region, findsWidgets);
        expect(
            tester
                .widget<AnnotatedRegion<SystemUiOverlayStyle>>(region.first)
                .value,
            SystemUiOverlayStyle.light);

        // The scrim: status bar + 56, the app bar's own gradient, no taps.
        expect(tester.getRect(_scrim), const Rect.fromLTWH(0, 0, 400, 86));
        final gradient =
            (tester.widget<DecoratedBox>(_scrim).decoration as BoxDecoration)
                .gradient! as LinearGradient;
        expect(gradient.colors, const [Color(0x99000000), Color(0x00000000)]);
        expect(gradient.begin, Alignment.topCenter);
        expect(gradient.end, Alignment.bottomCenter);
        expect(
            tester
                .widget<IgnorePointer>(find
                    .ancestor(of: _scrim, matching: find.byType(IgnorePointer))
                    .first)
                .ignoring,
            isTrue);

        // An image has no Mute.
        final buttons = tester
            .widgetList<OverlayIconButton>(find.byType(OverlayIconButton))
            .toList();
        expect([for (final b in buttons) b.tooltip], ['Back', 'More']);
        // Under the status bar, 4 in.
        expect(tester.getRect(_overlay(Icons.arrow_back_rounded)),
            const Rect.fromLTWH(4, 34, 48, 48));
        expect(tester.getRect(_overlay(Icons.more_vert_rounded)),
            const Rect.fromLTWH(400 - 52, 34, 48, 48));

        // The panel sits on the bottom edge and pads for the system bar.
        expect(tester.getBottomLeft(_panel).dy, 800);
        expect(800 - tester.getRect(find.byType(KiroPrimaryButton)).bottom,
            12 + 20);
        expect(tester.getTopLeft(_actions).dx, 16);
        expect(tester.takeException(), isNull);
      });

      testWidgets('held sideways with a cutout: nothing sits under it',
          (tester) async {
        await pumpPreview(tester,
            size: const Size(800, 360),
            viewPadding: const EdgeInsets.only(left: 40, right: 24));
        expect(tester.getRect(_overlay(Icons.arrow_back_rounded)).left, 44);
        expect(tester.getRect(_overlay(Icons.more_vert_rounded)).right,
            800 - 24 - 4);
        expect(tester.getRect(find.byType(KiroPrimaryButton)).left, 16 + 40);
        expect(tester.getRect(find.byType(KiroSecondaryButton)).right,
            800 - 24 - 16);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the panel is opaque, with a hairline on top; no blur',
          (tester) async {
        final c = await pumpPreview(tester);
        await loaded(tester, c);

        final panel = tester.widget<Material>(_panel);
        expect(panel.color, KiroTokens.surfaceContainerLowest);
        expect(panel.color!.a, 1.0);
        expect(panel.shape,
            const Border(top: BorderSide(color: KiroTokens.outlineVariant)));
        // The hairline is painted under the panel's content, so the 2 dp
        // progress line is not half covered by it.
        expect(panel.borderOnForeground, isFalse);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(KiroPrimaryButton), findsOneWidget);
        expect(find.byType(KiroSecondaryButton), findsOneWidget);
        expect(
            find.descendant(
                of: _panel, matching: find.byType(KiroPrimaryButton)),
            findsOneWidget);
        // Side by side, 8 apart, the same width.
        final save = tester.getRect(find.byType(KiroPrimaryButton));
        final share = tester.getRect(find.byType(KiroSecondaryButton));
        expect(share.left - save.right, 8);
        expect(save.width, share.width);
        expect(save.height, greaterThanOrEqualTo(44));
        // With no caption the buttons start 12 under the panel's top edge.
        expect(save.top - tester.getTopLeft(_panel).dy, 12);
      });

      testWidgets('with a caption: 12 above it, 8 between it and the buttons',
          (tester) async {
        fetch.gate = Completer<void>();
        await pumpPreview(tester);
        final caption = tester.getRect(_caption);
        final save = tester.getRect(find.byType(KiroPrimaryButton));
        // The progress line is the panel's first 2 dp.
        expect(caption.top - tester.getTopLeft(_panel).dy, 2 + 12);
        expect(save.top - caption.bottom, 8);
        expect(tester.widget<Text>(_caption).maxLines, 3);
      });

      testWidgets('Save and Share are 44 tall in 48 tall tap targets',
          (tester) async {
        final c = await pumpPreview(tester);
        await loaded(tester, c);
        final save = tester.getRect(find.byType(KiroPrimaryButton));
        final share = tester.getRect(find.byType(KiroSecondaryButton));
        expect(save.height, 44);
        expect(share.height, 44);
        expect(tester.getSize(_actions).height, 48);

        // 1 dp above the button: outside it, inside its target.
        await tester.tapAt(save.topCenter - const Offset(0, 1));
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.saving);
        await idle(tester, c, 'Save');
        expect(put, hasLength(1));

        // 1 dp under Share.
        await tester.tapAt(share.bottomCenter + const Offset(0, 1));
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.sharing);
        await idle(tester, c, 'Share');
        expect(shared, hasLength(1));

        // On the button itself one tap is one call.
        await tester.tap(find.byType(KiroPrimaryButton));
        await tester.pump();
        await idle(tester, c, 'Save');
        expect(put, hasLength(2));
        expect(fetch.log, [_full1]);
      });

      testWidgets(
          'tapping the picture hides the buttons and the panel, and brings '
          'them back', (tester) async {
        final c = await pumpPreview(tester);
        await loaded(tester, c);
        expect(_chrome(tester, _panel), (ignoring: false, opacity: 1.0));
        expect(_chrome(tester, _top), (ignoring: false, opacity: 1.0));

        await tester.tapAt(const Offset(200, 300));
        await tester.pump();
        expect(c.chromeVisible.value, isFalse);
        expect(_chrome(tester, _panel), (ignoring: true, opacity: 0.0));
        expect(_chrome(tester, _top), (ignoring: true, opacity: 0.0));
        expect(
            tester
                .widget<AnimatedOpacity>(find
                    .ancestor(
                        of: _panel, matching: find.byType(AnimatedOpacity))
                    .first)
                .duration,
            const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 200));
        // The scrim stays.
        expect(_scrim, findsOneWidget);

        // Where Save was: the tap is the picture's, not the button's.
        await tester.tapAt(tester.getCenter(find.byType(KiroPrimaryButton)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(put, isEmpty);
        expect(c.busy.value, WallpaperBusy.none);
        expect(c.chromeVisible.value, isTrue);
        expect(_chrome(tester, _panel), (ignoring: false, opacity: 1.0));
        expect(_chrome(tester, _top), (ignoring: false, opacity: 1.0));
      });

      testWidgets('Back closes the page and its controller', (tester) async {
        final c = await pushPreview(tester, wallpaperFixture(1));

        await tester.tap(find.byTooltip('Back'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(WallpaperPreviewView), findsNothing);
        expect(find.text('the grid'), findsOneWidget);
        expect(c.isClosed, isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('More: the source page and Hide', (tester) async {
        final c = await pumpPreview(tester);
        await loaded(tester, c);
        await openMore(tester);

        final rows =
            tester.widgetList<KiroListRow>(find.byType(KiroListRow)).toList();
        expect([for (final r in rows) r.title],
            ['Open source page', 'Hide this wallpaper']);
        expect(rows[0].subtitle, 'wallhaven.cc');
        expect(rows[0].icon, Icons.open_in_new_rounded);
        expect(rows[1].icon, Icons.visibility_off_outlined);
        expect(rows[1].subtitle, isNull);
        final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
        expect(sheet.backgroundColor, KiroTokens.surfaceContainerLow);

        await tester.tap(find.text('Open source page'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(launched, ['https://wallhaven.cc/w/ab0001']);
        expect(find.byType(KiroListRow), findsNothing);
        // Still on the preview.
        expect(find.byType(WallpaperPreviewView), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('More on a pin names pinterest.com', (tester) async {
        final c =
            await pumpPreview(tester, w: wallpaperFixture(2, pinterest: true));
        await loaded(tester, c);
        await openMore(tester);
        expect(
            tester.widget<KiroListRow>(find.byType(KiroListRow).first).subtitle,
            'pinterest.com');
      });

      testWidgets('More with an unknown source: only Hide', (tester) async {
        final c = await pumpPreview(tester,
            w: const Wallpaper(
                id: 'x',
                title: '',
                fileUrl: 'https://x.test/files/a.jpg',
                sourceId: 'who-knows'));
        // An unknown host: its own file is the thumbnail (rule 5), bounded.
        expect(tester.widget<ContentImage>(_thumb).url,
            'https://x.test/files/a.jpg');
        expect(tester.widget<ContentImage>(_thumb).cacheWidth, 480);
        await loaded(tester, c);
        await openMore(tester);

        final rows =
            tester.widgetList<KiroListRow>(find.byType(KiroListRow)).toList();
        expect([for (final r in rows) r.title], ['Hide this wallpaper']);
        expect(find.text('Open source page'), findsNothing);
      });

      testWidgets('while saving: both buttons off, the spinner on Save',
          (tester) async {
        putGate = Completer<void>();
        final c = await pumpPreview(tester);
        await loaded(tester, c);

        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.saving);
        expect(_primary(tester).onPressed, isNull);
        expect(_primary(tester).loading, isTrue);
        expect(_secondary(tester).onPressed, isNull);
        expect(_secondary(tester).loading, isFalse);
        await _waitFor(tester, () => put.isNotEmpty, 'the gallery');
        expect(_primary(tester).loading, isTrue);
        expect(_caption, findsNothing);

        putGate!.complete();
        await idle(tester, c, 'Save');
        expect(_primary(tester).onPressed, isNotNull);
        expect(_primary(tester).loading, isFalse);
        expect(_secondary(tester).onPressed, isNotNull);
        expect(put, hasLength(1));

        // The result is a line in the panel, not a floating notice.
        expect(find.text(_saved), findsOneWidget);
        expect(find.descendant(of: _panel, matching: find.text(_saved)),
            findsOneWidget);
        expect(
            tester
                .widget<Semantics>(find
                    .ancestor(of: _caption, matching: find.byType(Semantics))
                    .first)
                .properties
                .liveRegion,
            isTrue);
        expect(
            find.byWidgetPredicate(
                (w) => w.runtimeType.toString() == '_NoticeView'),
            findsNothing);

        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        expect(_caption, findsNothing);
      });

      testWidgets('while sharing: both buttons off, the spinner on Share',
          (tester) async {
        shareGate = Completer<void>();
        final c = await pumpPreview(tester);
        await loaded(tester, c);

        await tester.tap(find.text('Share'));
        await tester.pump();
        expect(c.busy.value, WallpaperBusy.sharing);
        expect(_primary(tester).onPressed, isNull);
        expect(_primary(tester).loading, isFalse);
        expect(_secondary(tester).onPressed, isNull);
        expect(_secondary(tester).loading, isTrue);
        await _waitFor(tester, () => shared.isNotEmpty, 'the share sheet');
        expect(shared.single.mime, 'image/png');
        expect(fetch.log, [_full1]);

        shareGate!.complete();
        await idle(tester, c, 'Share');
        // A good share says nothing.
        expect(_caption, findsNothing);
        expect(_secondary(tester).loading, isFalse);
        expect(copiesLeft(), isEmpty);
      });

      testWidgets('a share sheet that fails says so in the panel',
          (tester) async {
        shareError = StateError('sheet');
        final c = await pumpPreview(tester);
        await loaded(tester, c);
        await tester.tap(find.text('Share'));
        await tester.pump();
        await idle(tester, c, 'Share');
        expect(_captionText(tester), _shareFailed);
        expect(_retry, findsNothing);
      });

      testWidgets(
          'Hide: the id is hidden, the page closes, and Undo brings it back',
          (tester) async {
        final box =
            (await tester.runAsync(() => tempBox('wallpaper_preview_hide')))!;
        final grid =
            Get.put(WallpapersController(api: FakeContentApi(), box: box));
        final c = await pushPreview(tester, wallpaperFixture(1));
        await loaded(tester, c);

        await openMore(tester);
        await tester.tap(find.text('Hide this wallpaper'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));

        expect(grid.hidden, contains('w1'));
        expect(find.byType(WallpaperPreviewView), findsNothing);
        expect(find.text('the grid'), findsOneWidget);
        expect(find.text('Wallpaper hidden'), findsOneWidget);
        expect(find.text('You won’t see it on this device again.'),
            findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Undo'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(grid.hidden, isNot(contains('w1')));
        expect(find.text('Wallpaper hidden'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('no ad service is registered, and nothing asked for one',
          (tester) async {
        final c = await pumpPreview(tester);
        await loaded(tester, c);
        await tester.tap(find.text('Save'));
        await tester.pump();
        await idle(tester, c, 'Save');
        await tester.tap(find.text('Share'));
        await tester.pump();
        await idle(tester, c, 'Share');

        expect(Get.isRegistered<AdsService>(), isFalse);
        expect(put, hasLength(1));
        expect(shared, hasLength(1));
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          '360 dp wide at 1.3× text: nothing overflows, with the longest '
          'caption and with Retry', (tester) async {
        fetch.bytes = pngHeader(10335, 4134);
        final c = await pumpPreview(tester,
            size: const Size(360, 640), textScale: 1.3);
        await _waitFor(tester, () => c.tooLarge.value, 'the size check');
        expect(_captionText(tester), _tooLarge);
        expect(tester.takeException(), isNull);

        c.onPictureDecodeFailed();
        await tester.pump();
        expect(_captionText(tester), _pictureFailed);
        expect(_retry, findsOneWidget);
        expect(tester.takeException(), isNull);
        // The buttons keep their place inside the window.
        expect(tester.getRect(find.byType(KiroPrimaryButton)).left, 16);
        expect(
            tester.getRect(find.byType(KiroSecondaryButton)).right, 360 - 16);
      });

      testWidgets(
          'opened with no wallpaper: nothing is asked for and nothing throws',
          (tester) async {
        useFakeImages();
        await tester.pumpWidget(GetMaterialApp(
          theme: darkTheme,
          home: const WallpaperPreviewView(),
        ));
        await tester.pump();
        await tester.pump();
        expect(fetch.log, isEmpty);
        expect(platform.created, isEmpty);
        expect(find.byTooltip('Back'), findsOneWidget);
        expect(_primary(tester).onPressed, isNull);
        expect(_secondary(tester).onPressed, isNull);
        expect(tester.takeException(), isNull);
      });
    });
  });
}
