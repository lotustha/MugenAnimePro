import 'dart:io';
import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:suraj_anime/app/data/content/content_share.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_originals.dart';
import 'package:suraj_anime/app/data/manga/reader_extras.dart'
    show imageExtForBytes, imageMimeForExt;
import 'package:suraj_anime/app/utils/app_identity.dart';

/// How a Save ended.
enum SaveOutcome {
  /// It is in the gallery.
  saved,

  /// The viewer did not allow the app to add to the gallery.
  denied,

  /// The file could not be downloaded.
  downloadFailed,

  /// The file was there, and copying it or the gallery failed.
  failed,
}

/// How a Share ended.
enum ShareOutcome {
  /// The share sheet took the file (whether or not it was then sent).
  shared,

  /// The file could not be downloaded.
  downloadFailed,

  /// The file was there, and copying it or the share sheet failed.
  failed,
}

/// The first [count] bytes of [file], or all of it when it is shorter.
Future<Uint8List> readFileHead(File file, int count) async {
  final reader = await file.open();
  try {
    return await reader.read(count);
  } finally {
    await reader.close();
  }
}

/// A wallpaper's file on this device: fetched once into the originals cache,
/// and from there copied to the gallery or handed to the share sheet.
///
/// Everything it touches outside the app (the cache, the temp folder, the
/// gallery, the share sheet) is a function a test replaces. The originals
/// cache is [wallpaperOriginals] unless [fetch] is given: a caller that
/// brings its own cache brings its own [forget], [release] and
/// [sweepOriginals] too, and the ones it leaves out do nothing.
class WallpaperFiles {
  WallpaperFiles({
    Future<File> Function(
            String url, void Function(double? fraction) onProgress)?
        fetch,
    Future<void> Function(String url)? forget,
    void Function(String url)? release,
    Future<void> Function()? sweepOriginals,
    Future<Directory> Function()? tempDir,
    Future<bool> Function()? galleryAllowed,
    Future<void> Function(String path, {required bool video})? galleryPut,
    Future<void> Function(String path, String mime, String text)? shareFile,
  })  : _fetch = fetch ?? _fetchOriginal,
        _forget = forget ?? (fetch == null ? _forgetOriginal : _nothing),
        _release = release ?? (fetch == null ? _releaseOriginal : _ignore),
        _sweepOriginals =
            sweepOriginals ?? (fetch == null ? _sweepOriginalsFolder : _none),
        _tempDir = tempDir ?? getTemporaryDirectory,
        _galleryAllowed = galleryAllowed ?? _askGallery,
        _galleryPut = galleryPut ?? _putInGallery,
        _shareFile = shareFile ?? _openShareSheet;

  /// The album Save puts wallpapers in.
  static const album = kAppName;

  /// The folder, inside the temp folder, the copies are made in.
  static const folder = 'wallpapers';

  final Future<File> Function(
      String url, void Function(double? fraction) onProgress) _fetch;
  final Future<void> Function(String url) _forget;
  final void Function(String url) _release;
  final Future<void> Function() _sweepOriginals;
  final Future<Directory> Function() _tempDir;
  final Future<bool> Function() _galleryAllowed;
  final Future<void> Function(String path, {required bool video}) _galleryPut;
  final Future<void> Function(String path, String mime, String text) _shareFile;

  /// The file inside the originals cache: not a copy. A URL that is already
  /// there comes back without a request.
  static Future<File> _fetchOriginal(
          String url, void Function(double? fraction) onProgress) =>
      wallpaperOriginals.fetch(url, onProgress);

  static Future<void> _forgetOriginal(String url) =>
      wallpaperOriginals.forget(url);

  static void _releaseOriginal(String url) => wallpaperOriginals.release(url);

  static Future<void> _sweepOriginalsFolder() => wallpaperOriginals.sweep();

  static Future<void> _nothing(String url) async {}

  static void _ignore(String url) {}

  static Future<void> _none() async {}

  static Future<bool> _askGallery() async =>
      await Gal.hasPermission(toAlbum: true) ||
      await Gal.requestPermission(toAlbum: true);

  static Future<void> _putInGallery(String path, {required bool video}) => video
      ? Gal.putVideo(path, album: album)
      : Gal.putImage(path, album: album);

  static Future<void> _openShareSheet(String path, String mime, String text) =>
      SharePlus.instance
          .share(ShareParams(files: [XFile(path, mimeType: mime)], text: text));

  /// The originals-cache file for [url], downloaded if it is not there.
  /// [onProgress] gets the fraction downloaded so far, or null while the
  /// size is not known. Throws when the download fails.
  ///
  /// The cache keeps the file for this caller until [releaseUrl].
  Future<File> cachedUrl(String url,
          {void Function(double? fraction)? onProgress}) =>
      _fetch(url, onProgress ?? (_) {});

  /// Drops [url] from the originals cache, so the next [cachedUrl] downloads
  /// it again. Never throws.
  Future<void> forgetUrl(String url) async {
    try {
      await _forget(url);
    } catch (_) {
      // Nothing to forget, or a file that is in use: the next fetch decides.
    }
  }

  /// Says the caller is done with [url], once for each [cachedUrl] of it
  /// that did not fail: a download nobody else waits for is stopped, and the
  /// cache may drop the file when it needs the room. Never throws.
  void releaseUrl(String url) {
    try {
      _release(url);
    } catch (_) {
      // Nothing was held.
    }
  }

  Future<Directory> _copies() async =>
      Directory('${(await _tempDir()).path}/$folder');

  /// The extension [w]'s file has: `mp4` for a video, else what its first
  /// bytes say it is (a `.jpg` address can hold a PNG).
  Future<String> _extension(Wallpaper w, File cached) async =>
      w.isVideo ? 'mp4' : imageExtForBytes(await readFileHead(cached, 16));

  // Shared by every instance: each page has its own.
  static int _copySerial = 0;

  /// A copy of the cache file [cached] under a name the gallery and the
  /// share sheet can use: `<temp>/wallpapers/<n>/kiro_wallpaper_<id>.<ext>`.
  /// The cache keeps its own file, under its own name. The bytes are copied
  /// by the system and never pass through the Dart heap.
  ///
  /// Each copy is in a folder of its own (`<n>`): the name depends only on
  /// the wallpaper, and two saves of one wallpaper can run at once (Save,
  /// back, open it again, Save), each deleting its copy when it ends.
  Future<File> tempCopy(Wallpaper w, File cached) async {
    final ext = await _extension(w, cached);
    final dir = Directory('${(await _copies()).path}/'
        '${DateTime.now().microsecondsSinceEpoch}_${_copySerial++}');
    await dir.create(recursive: true);
    // The id is the server's: nothing of it may act as a path.
    final id = w.id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
    final copy = File('${dir.path}/kiro_wallpaper_$id.$ext');
    try {
      return await cached.copy(copy.path);
    } catch (_) {
      // Half a copy is of no use to anyone.
      await _delete(copy);
      rethrow;
    }
  }

  /// Deletes a copy [tempCopy] made, and the folder made for it.
  static Future<void> _delete(File? copy) async {
    if (copy == null) return;
    try {
      await copy.parent.delete(recursive: true);
    } catch (_) {
      // Left for sweep().
    }
  }

  /// Saves [w] to the gallery album [album]. Permission is asked for first,
  /// so a viewer who refuses downloads nothing.
  ///
  /// [source] is where the cache file comes from; by default it is fetched
  /// here. The preview passes the download it already has.
  Future<SaveOutcome> save(Wallpaper w,
      {Future<File> Function()? source}) async {
    try {
      if (!await _galleryAllowed()) return SaveOutcome.denied;
    } catch (_) {
      return SaveOutcome.failed;
    }
    final File cached;
    try {
      cached = await (source ?? () => cachedUrl(w.fileUrl))();
    } catch (_) {
      return SaveOutcome.downloadFailed;
    }
    File? copy;
    try {
      copy = await tempCopy(w, cached);
      await _galleryPut(copy.path, video: w.isVideo);
      return SaveOutcome.saved;
    } catch (_) {
      return SaveOutcome.failed;
    } finally {
      // The gallery has its own copy by now. The cache file is never
      // deleted here: Share and Set read it next.
      await _delete(copy);
      // Fetched here, so let go of here; a [source]'s file is its owner's.
      if (source == null) releaseUrl(w.fileUrl);
    }
  }

  /// Hands [w]'s file to the share sheet with [wallpaperShareText].
  /// [source] as in [save].
  Future<ShareOutcome> share(Wallpaper w,
      {Future<File> Function()? source}) async {
    final File cached;
    try {
      cached = await (source ?? () => cachedUrl(w.fileUrl))();
    } catch (_) {
      return ShareOutcome.downloadFailed;
    }
    File? copy;
    try {
      copy = await tempCopy(w, cached);
      final name = copy.path;
      final ext = name.substring(name.lastIndexOf('.') + 1);
      await _shareFile(
        name,
        w.isVideo ? 'video/mp4' : imageMimeForExt(ext),
        wallpaperShareText(w),
      );
      return ShareOutcome.shared;
    } catch (_) {
      return ShareOutcome.failed;
    } finally {
      await _delete(copy);
      if (source == null) releaseUrl(w.fileUrl);
    }
  }

  /// Empties the folder the copies are made in, and has the originals cache
  /// delete what an earlier run left in its own. A process that dies in the
  /// middle of a Save or a Share skips the `finally` that deletes its copy,
  /// and the originals cache only knows the files of the run that fetched
  /// them. This is called when the app starts. Never throws.
  Future<void> sweep() async {
    try {
      final dir = await _copies();
      if (await dir.exists()) {
        await for (final entry in dir.list()) {
          try {
            await entry.delete(recursive: true);
          } catch (_) {
            // In use, or gone already: the next start tries again.
          }
        }
      }
    } catch (_) {
      // No temp folder to look in: nothing to sweep.
    }
    try {
      await _sweepOriginals();
    } catch (_) {
      // The next start tries again.
    }
  }
}
