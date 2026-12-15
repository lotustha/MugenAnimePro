import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/content_share.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_files.dart';

import 'content_test_support.dart';

/// JPEG magic and a little more: enough for the extension to be read.
final Uint8List _jpegBytes = jpegHeader(736, 1308);

void main() {
  late Directory root;
  late Directory temp;
  late FakeWallpaperFetch fetch;
  late List<({String path, bool video, bool existed, List<int> bytes})> put;
  late List<({String path, String mime, String text, bool existed})> shared;
  late bool allowed;
  Object? allowedError;
  Object? putError;
  Object? shareError;
  Completer<void>? putGate;
  late int originalsSwept;
  Object? sweepError;

  setUp(() {
    root = Directory.systemTemp.createTempSync('wallpaper_files');
    temp = Directory('${root.path}/tmp')..createSync();
    fetch = FakeWallpaperFetch(Directory('${root.path}/cache')..createSync());
    put = [];
    shared = [];
    allowed = true;
    allowedError = null;
    putError = null;
    shareError = null;
    putGate = null;
    originalsSwept = 0;
    sweepError = null;
  });
  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  WallpaperFiles files({Future<Directory> Function()? tempDir}) =>
      WallpaperFiles(
        fetch: fetch.call,
        forget: fetch.forget,
        release: fetch.release,
        sweepOriginals: () async {
          originalsSwept++;
          final e = sweepError;
          if (e != null) throw e;
        },
        tempDir: tempDir ?? () async => temp,
        galleryAllowed: () async {
          final e = allowedError;
          if (e != null) throw e;
          return allowed;
        },
        galleryPut: (path, {required video}) async {
          final file = File(path);
          final there = file.existsSync();
          put.add((
            path: path,
            video: video,
            existed: there,
            bytes: there ? file.readAsBytesSync() : const <int>[],
          ));
          await putGate?.future;
          final e = putError;
          if (e != null) throw e;
        },
        shareFile: (path, mime, text) async {
          shared.add((
            path: path,
            mime: mime,
            text: text,
            existed: File(path).existsSync(),
          ));
          final e = shareError;
          if (e != null) throw e;
        },
      );

  Directory copies() => Directory('${temp.path}/wallpapers');

  /// What is left in the folder the copies are made in.
  List<String> left() => copies().existsSync()
      ? [for (final e in copies().listSync()) e.uri.pathSegments.last]
      : const <String>[];

  String nameOf(String path) => File(path).uri.pathSegments.last;

  group('cachedUrl', () {
    test('asks the cache once and hands back its own file, with progress',
        () async {
      fetch.fractions = [0.5, 1.0];
      final seen = <double?>[];

      final file =
          await files().cachedUrl('https://x.test/a.jpg', onProgress: seen.add);

      expect(fetch.log, ['https://x.test/a.jpg']);
      expect(file.path, fetch.returned.single.path);
      expect(file.path, startsWith(fetch.dir.path));
      expect(seen, [0.5, 1.0]);
      expect(left(), isEmpty);
    });

    test('with nobody listening to the progress it still answers', () async {
      fetch.fractions = [0.25, null];
      final file = await files().cachedUrl('https://x.test/a.jpg');
      expect(file.path, fetch.returned.single.path);
    });

    test('a failed fetch is the caller’s to handle', () async {
      fetch.fail = true;
      await expectLater(
          files().cachedUrl('https://x.test/a.jpg'), throwsA(anything));
      expect(fetch.log, ['https://x.test/a.jpg']);
    });
  });

  group('forgetUrl', () {
    test('tells the cache to drop the url', () async {
      await files().forgetUrl('u');
      expect(fetch.forgotten, ['u']);
    });

    test('never throws', () async {
      fetch.forgetFails = true;
      await files().forgetUrl('u');
      expect(fetch.forgotten, ['u']);
    });
  });

  group('releaseUrl', () {
    test('tells the cache the caller is done with the url', () {
      files()
        ..releaseUrl('u')
        ..releaseUrl('v');
      expect(fetch.released, ['u', 'v']);
    });

    test('never throws', () {
      WallpaperFiles(
              fetch: fetch.call, release: (_) => throw StateError('not held'))
          .releaseUrl('u');
    });

    test('with a cache of the test’s own and no release given, does nothing',
        () {
      WallpaperFiles(fetch: fetch.call).releaseUrl('u');
      expect(fetch.released, isEmpty);
    });
  });

  group('readFileHead', () {
    test('the first bytes, or the whole file when it is shorter', () async {
      final file = File('${root.path}/h')..writeAsBytesSync([1, 2, 3, 4, 5, 6]);
      expect(await readFileHead(file, 4), [1, 2, 3, 4]);
      expect(await readFileHead(file, 64), [1, 2, 3, 4, 5, 6]);
    });
  });

  group('tempCopy', () {
    test('PNG bytes behind a .jpg address are copied as .png', () async {
      final cached = await fetch.call('https://x.test/a.jpg', (_) {});

      final copy = await files().tempCopy(wallpaperFixture(1), cached);

      expect(nameOf(copy.path), 'kiro_wallpaper_w1.png');
      // In a folder of its own, inside the copies folder.
      expect(copy.parent.parent.path, copies().path);
      expect(copy.parent.listSync(), hasLength(1));
      expect(copy.readAsBytesSync(), kOnePixelPng);
      // A copy: the cache's file is where it was.
      expect(cached.existsSync(), isTrue);
      expect(cached.readAsBytesSync(), kOnePixelPng);
    });

    test('JPEG bytes are copied as .jpg', () async {
      fetch.bytes = _jpegBytes;
      final cached = await fetch.call('https://x.test/a.png', (_) {});

      final copy =
          await files().tempCopy(wallpaperFixture(2, pinterest: true), cached);

      expect(nameOf(copy.path), 'kiro_wallpaper_w2.jpg');
      expect(copy.readAsBytesSync(), _jpegBytes);
      expect(cached.existsSync(), isTrue);
    });

    test('a video is copied as .mp4 whatever its bytes are', () async {
      final cached = await fetch.call('https://x.test/v', (_) {});

      final copy =
          await files().tempCopy(wallpaperFixture(4, video: true), cached);

      expect(nameOf(copy.path), 'kiro_wallpaper_w4.mp4');
      expect(cached.existsSync(), isTrue);
    });

    test('a second copy of the same wallpaper is a file of its own', () async {
      final cached = await fetch.call('https://x.test/a.jpg', (_) {});
      final first = await files().tempCopy(wallpaperFixture(1), cached);
      // Another page's files object, as when the preview is opened again.
      final again = await files().tempCopy(wallpaperFixture(1), cached);
      expect(nameOf(again.path), nameOf(first.path));
      expect(again.path, isNot(first.path));
      expect(first.existsSync(), isTrue);
      expect(again.readAsBytesSync(), kOnePixelPng);
      expect(left(), hasLength(2));
    });

    test('an id cannot name a file outside the folder', () async {
      final cached = await fetch.call('https://x.test/a.jpg', (_) {});
      const w = Wallpaper(
          id: '../../up/and\\out', title: '', fileUrl: 'https://x.test/a.jpg');

      final copy = await files().tempCopy(w, cached);

      expect(copy.parent.parent.path, copies().path);
      expect(nameOf(copy.path), isNot(contains('..')));
      expect(nameOf(copy.path), startsWith('kiro_wallpaper_'));
      expect(nameOf(copy.path), endsWith('.png'));
      expect(left(), hasLength(1));
    });
  });

  group('save', () {
    test('the album Save fills carries the app\'s name', () {
      // The caption after a save sends the viewer to "the Kiro album".
      expect(WallpaperFiles.album, 'Mugen Pro');
    });

    test('refused permission is "denied" before anything is downloaded',
        () async {
      allowed = false;

      expect(await files().save(wallpaperFixture(1)), SaveOutcome.denied);

      expect(fetch.log, isEmpty);
      expect(put, isEmpty);
      expect(left(), isEmpty);
    });

    test('an image goes to the gallery with its real extension', () async {
      final w = wallpaperFixture(1);

      expect(await files().save(w), SaveOutcome.saved);

      expect(fetch.log, [w.fileUrl]);
      expect(put, hasLength(1));
      expect(nameOf(put.single.path), 'kiro_wallpaper_w1.png');
      expect(put.single.video, isFalse);
      expect(put.single.existed, isTrue);
      expect(put.single.bytes, kOnePixelPng);
      // The copy is gone, the cache's file is not.
      expect(left(), isEmpty);
      expect(fetch.returned.single.existsSync(), isTrue);
      // It fetched the file itself, so it is the one to let go of it.
      expect(fetch.released, [w.fileUrl]);
    });

    test('a video goes to the gallery as a video, from its mp4', () async {
      final w = wallpaperFixture(4, video: true);

      expect(await files().save(w), SaveOutcome.saved);

      expect(fetch.log, [w.fileUrl]);
      expect(fetch.log.single, endsWith('.mp4'));
      expect(nameOf(put.single.path), 'kiro_wallpaper_w4.mp4');
      expect(put.single.video, isTrue);
      expect(left(), isEmpty);
      expect(fetch.returned.single.existsSync(), isTrue);
    });

    test('with a source nothing is fetched: the file on hand is what is saved',
        () async {
      final onHand = File('${root.path}/on_hand')..writeAsBytesSync(_jpegBytes);

      expect(
          await files().save(wallpaperFixture(1), source: () async => onHand),
          SaveOutcome.saved);

      expect(fetch.log, isEmpty);
      expect(put.single.path, isNot(onHand.path));
      expect(nameOf(put.single.path), 'kiro_wallpaper_w1.jpg');
      expect(put.single.bytes, _jpegBytes);
      expect(onHand.existsSync(), isTrue);
      expect(left(), isEmpty);
      // The file is its owner's to let go of.
      expect(fetch.released, isEmpty);
    });

    test('a download that fails is "downloadFailed"', () async {
      fetch.fail = true;

      expect(
          await files().save(wallpaperFixture(1)), SaveOutcome.downloadFailed);

      expect(put, isEmpty);
      expect(left(), isEmpty);
      // Nothing was fetched, so there is nothing to let go of.
      expect(fetch.released, isEmpty);
    });

    test('a source that fails is "downloadFailed"', () async {
      expect(
          await files().save(wallpaperFixture(1),
              source: () async => throw const SocketException('no')),
          SaveOutcome.downloadFailed);
      expect(put, isEmpty);
      expect(left(), isEmpty);
    });

    test('a gallery that refuses the file is "failed", and the copy is gone',
        () async {
      putError = StateError('gallery');

      expect(await files().save(wallpaperFixture(1)), SaveOutcome.failed);

      expect(put, hasLength(1));
      expect(left(), isEmpty);
      expect(fetch.returned.single.existsSync(), isTrue);
      expect(fetch.released, [wallpaperFixture(1).fileUrl]);
    });

    // Save, back, open the same wallpaper again, Save: the first save is
    // still in the gallery call when the second one ends and tidies up.
    test('two saves of one wallpaper at once do not take each other’s copy',
        () async {
      final w = wallpaperFixture(1);
      putGate = Completer<void>();
      final first = files().save(w);
      while (put.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      final gateOfFirst = putGate!;
      putGate = null;

      expect(await files().save(w), SaveOutcome.saved);

      expect(put, hasLength(2));
      expect(put[1].path, isNot(put[0].path));
      // The first save's copy is still where the gallery was told it is.
      expect(File(put[0].path).existsSync(), isTrue);
      gateOfFirst.complete();
      expect(await first, SaveOutcome.saved);
      expect(left(), isEmpty);
    });

    test('a cache file that cannot be copied is "failed"', () async {
      final gone = File('${root.path}/not_there');

      expect(await files().save(wallpaperFixture(1), source: () async => gone),
          SaveOutcome.failed);

      expect(put, isEmpty);
      expect(left(), isEmpty);
    });

    test('a permission check that throws is "failed", with no download',
        () async {
      allowedError = StateError('no plugin');

      expect(await files().save(wallpaperFixture(1)), SaveOutcome.failed);

      expect(fetch.log, isEmpty);
      expect(put, isEmpty);
    });
  });

  group('share', () {
    test('an image is shared with its type and the share text', () async {
      final w = wallpaperFixture(1);

      expect(await files().share(w), ShareOutcome.shared);

      expect(fetch.log, [w.fileUrl]);
      expect(shared, hasLength(1));
      expect(nameOf(shared.single.path), 'kiro_wallpaper_w1.png');
      expect(shared.single.mime, 'image/png');
      expect(shared.single.text, wallpaperShareText(w));
      expect(shared.single.existed, isTrue);
      expect(left(), isEmpty);
      expect(fetch.returned.single.existsSync(), isTrue);
      expect(fetch.released, [fetch.log.single]);
    });

    test('JPEG bytes are shared as image/jpeg', () async {
      fetch.bytes = _jpegBytes;
      await files().share(wallpaperFixture(2, pinterest: true));
      expect(nameOf(shared.single.path), 'kiro_wallpaper_w2.jpg');
      expect(shared.single.mime, 'image/jpeg');
    });

    test('a video is shared as video/mp4', () async {
      final w = wallpaperFixture(4, video: true);
      expect(await files().share(w), ShareOutcome.shared);
      expect(fetch.log, [w.fileUrl]);
      expect(nameOf(shared.single.path), 'kiro_wallpaper_w4.mp4');
      expect(shared.single.mime, 'video/mp4');
      expect(shared.single.text, wallpaperShareText(w));
    });

    test('with a source nothing is fetched', () async {
      final onHand = File('${root.path}/on_hand')
        ..writeAsBytesSync(kOnePixelPng);
      expect(
          await files().share(wallpaperFixture(1), source: () async => onHand),
          ShareOutcome.shared);
      expect(fetch.log, isEmpty);
      expect(shared.single.path, isNot(onHand.path));
      expect(onHand.existsSync(), isTrue);
      expect(left(), isEmpty);
      expect(fetch.released, isEmpty);
    });

    test('a download that fails is "downloadFailed"', () async {
      fetch.fail = true;
      expect(await files().share(wallpaperFixture(1)),
          ShareOutcome.downloadFailed);
      expect(shared, isEmpty);
      expect(left(), isEmpty);
    });

    test('a share sheet that throws is "failed", and the copy is gone',
        () async {
      shareError = StateError('sheet');
      expect(await files().share(wallpaperFixture(1)), ShareOutcome.failed);
      expect(shared, hasLength(1));
      expect(left(), isEmpty);
      expect(fetch.returned.single.existsSync(), isTrue);
    });
  });

  group('sweep', () {
    test('empties the folder of stale copies', () async {
      copies().createSync(recursive: true);
      File('${copies().path}/kiro_wallpaper_a.png').writeAsBytesSync([1]);
      File('${copies().path}/kiro_wallpaper_b.mp4').writeAsBytesSync([2]);
      // Something next to the folder is not ours to delete.
      final other = File('${temp.path}/other.txt')..writeAsBytesSync([3]);

      await files().sweep();

      expect(left(), isEmpty);
      expect(other.existsSync(), isTrue);
    });

    test('empties a copy’s own folder too', () async {
      final cached = await fetch.call('https://x.test/a.jpg', (_) {});
      await files().tempCopy(wallpaperFixture(1), cached);
      expect(left(), hasLength(1));
      await files().sweep();
      expect(left(), isEmpty);
    });

    // The originals cache only knows the files of this run.
    test('has the originals cache delete what an earlier run left', () async {
      await files().sweep();
      expect(originalsSwept, 1);
    });

    test('does not throw when the originals cache cannot be swept', () async {
      sweepError = StateError('no folder');
      await files().sweep();
      expect(originalsSwept, 1);
    });

    test('with no temp folder the originals cache is still swept', () async {
      await files(tempDir: () async => throw StateError('no path provider'))
          .sweep();
      expect(originalsSwept, 1);
    });

    test('does not throw when the folder is missing', () async {
      expect(copies().existsSync(), isFalse);
      await files().sweep();
      expect(left(), isEmpty);
    });

    test('does not throw when there is no temp folder to look in', () async {
      await files(tempDir: () async => throw StateError('no path provider'))
          .sweep();
    });
  });

  group('wallpaperShareText', () {
    test('a wallpaper with a known source names it', () {
      const w = Wallpaper(
        id: 'a',
        title: 't',
        fileUrl: 'https://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.png',
        sourceId: 'wh_8gpwmy',
      );
      expect(
          wallpaperShareText(w),
          'Wallpaper from Mugen Pro\n'
          'Source: https://wallhaven.cc/w/8gpwmy\n'
          'https://play.google.com/store/apps/details?id=com.mugenstream.pro');
      expect(wallpaperShareText(w), endsWith('\n$kPlayStoreUrl'));
    });

    test('a pin names its pin', () {
      final w = wallpaperFixture(2, pinterest: true);
      expect(
          wallpaperShareText(w),
          'Wallpaper from Mugen Pro\n'
          'Source: https://www.pinterest.com/pin/617837642705320002/\n'
          '$kPlayStoreUrl');
    });

    test('an unknown source is left out', () {
      const w = Wallpaper(
          id: 'a', title: 't', fileUrl: 'https://x.test/a.jpg', sourceId: '?');
      expect(
          wallpaperShareText(w), 'Wallpaper from Mugen Pro\n$kPlayStoreUrl');
    });
  });
}
