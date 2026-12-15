import 'dart:async';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show FileService, FileServiceResponse;
import 'package:path_provider/path_provider.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';

/// What a fetch ends in when its download was stopped because nobody was
/// waiting for it any more.
class OriginalCancelled implements Exception {
  const OriginalCancelled();

  @override
  String toString() => 'The wallpaper download was cancelled';
}

/// One download that is running, and everyone who waits for it.
class _Download {
  _Download(this.url, this.name);

  final String url;

  /// The file's name in the folder once it is whole; `<name>.part` until
  /// then.
  final String name;
  final done = Completer<File>();
  final listeners = <void Function(double? fraction)>[];

  /// How many fetches are waiting and have not been released.
  int waiting = 0;
  bool cancelled = false;

  /// Stops whatever the download is waiting on right now.
  void Function()? abort;

  void report(double? fraction) {
    for (final listener in List.of(listeners)) {
      try {
        listener(fraction);
      } catch (_) {
        // A listener's own trouble does not stop the download.
      }
    }
  }
}

/// The originals cache: full-size wallpaper files, downloaded when a preview
/// opens and read again by Save, Set and Share, so one wallpaper is
/// downloaded once. An original can be 20 MB, so it is small and short-lived:
///
/// - it keeps at most [keep] files: the one used longest ago is dropped
///   first, and never one a page is still using;
/// - a download nobody waits for any more is stopped, and its half file
///   deleted;
/// - no download waits for another;
/// - what an earlier run left in the folder is deleted the first time this
///   one downloads, and by [sweep].
///
/// It is not a `CacheManager`: `flutter_cache_manager` 3.5 only drops files
/// it has not touched for a day, whatever its file limit says, and cannot
/// stop a download once it has started (the next page's request then waits
/// in a queue behind downloads for pages that have closed).
///
/// Every [fetch] that does not fail holds its file until [release] is called
/// for that url. A file that is held is never dropped.
class WallpaperOriginals {
  WallpaperOriginals({
    FileService? service,
    Future<Directory> Function()? tempDir,
    this.keep = 3,
  })  : service =
            service ?? TimedFileService(timeout: const Duration(seconds: 30)),
        _tempDir = tempDir ?? getTemporaryDirectory;

  /// The folder, inside the temp folder, the files are kept in.
  static const folder = 'wallpaper_originals';

  /// Where the files come from: by default over HTTP, giving up after 30 s
  /// with no first byte, or 30 s of silence in the middle of a file.
  final FileService service;

  /// How many files there may be, not counting those a page is using when
  /// they alone are more.
  final int keep;

  final Future<Directory> Function() _tempDir;

  // Whole files by url, the one used longest ago first.
  final Map<String, File> _ready = {};
  final Map<String, int> _holds = {};
  final Map<String, _Download> _running = {};

  // Every file of this run starts with this, so what an earlier run left is
  // told apart by its name.
  final String _prefix =
      'original_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_';
  int _serial = 0;
  Future<Directory>? _opened;

  /// The file for [url], downloaded if it is not here. [onProgress] gets the
  /// fraction downloaded so far, or null while the size is not known.
  ///
  /// Throws when the download fails, and [OriginalCancelled] when it was
  /// stopped because every caller waiting for it called [release].
  Future<File> fetch(
      String url, void Function(double? fraction) onProgress) async {
    final known = _ready[url];
    if (known == null) {
      var job = _running[url];
      if (job == null) {
        job = _Download(url, '$_prefix${_serial++}');
        // Its waiters hear of a failure; with none left, nobody has to.
        job.done.future.ignore();
        _running[url] = job;
        unawaited(_download(job));
      }
      job.waiting++;
      job.listeners.add(onProgress);
      return job.done.future;
    }
    // Held before the look at the disk, so nothing drops it meanwhile.
    _holds[url] = (_holds[url] ?? 0) + 1;
    final there = await known.exists();
    if (identical(_ready[url], known)) {
      if (there) {
        // Used last.
        _ready.remove(url);
        _ready[url] = known;
        return known;
      }
      // The system emptied the temp folder under us.
      _ready.remove(url);
    }
    // Not the file that is wanted any more: the hold goes to the download.
    release(url);
    return fetch(url, onProgress);
  }

  /// Says one caller of [fetch] is done with [url].
  ///
  /// A download every caller has left is stopped. A file nobody holds stays
  /// until the cache needs the room. One release that nobody is owed does
  /// nothing.
  void release(String url) {
    final held = _holds[url] ?? 0;
    if (held > 0) {
      if (held == 1) {
        _holds.remove(url);
      } else {
        _holds[url] = held - 1;
      }
      _trim();
      return;
    }
    final job = _running[url];
    if (job == null || job.waiting == 0) return;
    job.waiting--;
    if (job.waiting > 0) return;
    _running.remove(url);
    job.cancelled = true;
    if (!job.done.isCompleted) {
      job.done.completeError(const OriginalCancelled(), StackTrace.current);
    }
    job.abort?.call();
  }

  /// Deletes [url]'s file, so the next [fetch] downloads it again. A
  /// download that is running is left alone: it is a new file already. The
  /// holds on it stay with their callers, who still [release] them.
  Future<void> forget(String url) => _delete(_ready.remove(url));

  /// Deletes what an earlier run left in the folder: this run cannot find
  /// those files again, so they would stay for good. Never throws.
  Future<void> sweep() async {
    try {
      await _clear(await _path());
    } catch (_) {
      // No temp folder to look in: nothing to sweep.
    }
  }

  Future<Directory> _path() async =>
      Directory('${(await Future.sync(_tempDir)).path}/$folder');

  Future<void> _clear(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entry in dir.list(followLinks: false)) {
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (name.startsWith(_prefix)) continue;
      try {
        await entry.delete(recursive: true);
      } catch (_) {
        // In use, or gone already: the next start tries again.
      }
    }
  }

  /// The folder, cleared of an earlier run's files the first time.
  Future<Directory> _folder() async {
    final dir = await (_opened ??= _open());
    // The system may have emptied the temp folder since.
    await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _open() async {
    final Directory dir;
    try {
      dir = await _path();
    } catch (_) {
      // Not remembered: the next download looks again.
      _opened = null;
      rethrow;
    }
    try {
      await _clear(dir);
    } catch (_) {
      // What could not be listed is left for the next start.
    }
    return dir;
  }

  Future<void> _download(_Download job) async {
    File? written;
    try {
      final dir = await _folder();
      if (job.cancelled) throw const OriginalCancelled();
      final response = await _answer(job);
      if (job.cancelled || response.statusCode != HttpStatus.ok) {
        _discard(response);
        throw job.cancelled
            ? const OriginalCancelled()
            : HttpException(
                'The wallpaper host answered ${response.statusCode}',
                uri: Uri.tryParse(job.url));
      }
      final part = File('${dir.path}/${job.name}.part');
      written = part;
      final received = await _write(job, response, part);
      if (received == 0) {
        throw HttpException('The wallpaper host sent an empty file',
            uri: Uri.tryParse(job.url));
      }
      // Under its own name only once it is whole.
      final file = await part.rename('${dir.path}/${job.name}');
      written = file;
      if (job.cancelled) throw const OriginalCancelled();
      written = null;
      _finish(job, file);
    } catch (error, stack) {
      if (identical(_running[job.url], job)) _running.remove(job.url);
      if (!job.done.isCompleted) job.done.completeError(error, stack);
      await _delete(written);
    }
  }

  /// The host's answer, or [OriginalCancelled] as soon as the download is
  /// stopped. An answer that comes after that is closed unread.
  Future<FileServiceResponse> _answer(_Download job) {
    final first = Completer<FileServiceResponse>();
    job.abort = () {
      if (!first.isCompleted) first.completeError(const OriginalCancelled());
    };
    Future<FileServiceResponse>.sync(() => service.get(job.url)).then(
      (response) {
        if (first.isCompleted) {
          _discard(response);
        } else {
          first.complete(response);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!first.isCompleted) first.completeError(error, stack);
      },
    );
    return first.future.whenComplete(() => job.abort = null);
  }

  /// Writes the body to [part], one chunk at a time (the next is not read
  /// before the last is on disk). Returns how many bytes there were.
  Future<int> _write(
      _Download job, FileServiceResponse response, File part) async {
    final RandomAccessFile out;
    try {
      out = await part.open(mode: FileMode.write);
    } catch (_) {
      _discard(response);
      rethrow;
    }
    var received = 0;
    try {
      if (job.cancelled) {
        _discard(response);
        throw const OriginalCancelled();
      }
      final total = response.contentLength;
      final chunks = StreamIterator<List<int>>(response.content);
      // Closes the connection, and ends a wait for the next chunk.
      job.abort = () => unawaited(_stop(chunks));
      try {
        while (await chunks.moveNext()) {
          final chunk = chunks.current;
          await out.writeFrom(chunk);
          received += chunk.length;
          if (job.cancelled) break;
          job.report(total == null || total <= 0 ? null : received / total);
        }
      } finally {
        job.abort = null;
        await _stop(chunks);
      }
      if (job.cancelled) throw const OriginalCancelled();
    } finally {
      try {
        await out.close();
      } catch (_) {
        // Deleted next, whole or not.
      }
    }
    return received;
  }

  static Future<void> _stop(StreamIterator<List<int>> chunks) async {
    try {
      await chunks.cancel();
    } catch (_) {
      // Closed already.
    }
  }

  void _finish(_Download job, File file) {
    if (identical(_running[job.url], job)) _running.remove(job.url);
    _ready[job.url] = file;
    // Those still waiting now hold the file.
    final holds = (_holds[job.url] ?? 0) + job.waiting;
    if (holds > 0) _holds[job.url] = holds;
    job.done.complete(file);
    _trim();
  }

  /// Drops the files used longest ago until [keep] are left, passing over
  /// any that somebody holds.
  void _trim() {
    if (_ready.length <= keep) return;
    for (final url in _ready.keys.toList()) {
      if (_ready.length <= keep) return;
      if ((_holds[url] ?? 0) > 0) continue;
      unawaited(_delete(_ready.remove(url)));
    }
  }

  /// A body nobody will read has to be listened to and cancelled, or the
  /// connection stays open.
  static void _discard(FileServiceResponse response) {
    try {
      unawaited(
          response.content.listen(null).cancel().catchError((Object _) {}));
    } catch (_) {
      // Already closed, or already listened to: nothing left to release.
    }
  }

  static Future<void> _delete(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // In use: left for the next start's sweep.
    }
  }
}

/// The app's own originals cache. Every preview page's files go through it.
final WallpaperOriginals wallpaperOriginals = WallpaperOriginals();
