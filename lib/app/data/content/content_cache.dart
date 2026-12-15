import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// A [FileService] with a timeout and a lower fetch limit.
///
/// `flutter_cache_manager` has no timeout of its own and allows 10 fetches at
/// a time; a host that never answers, or that stops halfway through a file,
/// would otherwise hold one of those slots for good, and a tile would stay a
/// loading box for ever.
///
/// [timeout] is used twice: as the longest wait for the response's first
/// byte (its headers), and after that as the longest silence between two
/// chunks of the body. It is never a limit on the whole download, so a large
/// file that keeps coming is not cut off.
class TimedFileService extends FileService {
  TimedFileService({
    FileService? inner,
    this.timeout = const Duration(seconds: 15),
    int maxConcurrent = 6,
  }) : _inner = inner ?? HttpFileService() {
    concurrentFetches = maxConcurrent;
  }

  final FileService _inner;
  final Duration timeout;

  @override
  Future<FileServiceResponse> get(String url,
      {Map<String, String>? headers}) async {
    final pending = _inner.get(url, headers: headers);
    final FileServiceResponse response;
    try {
      response = await pending.timeout(timeout);
    } on TimeoutException {
      // Nobody will read an answer that comes now. Its body has to be
      // listened to and cancelled, or the connection stays open.
      unawaited(pending.then<void>(_discard, onError: (Object _) {}));
      rethrow;
    }
    return _IdleTimedResponse(response, timeout);
  }

  static Future<void> _discard(FileServiceResponse late) async {
    try {
      await late.content.listen(null).cancel();
    } catch (_) {
      // Already closed, or already listened to: nothing left to release.
    }
  }
}

/// The inner response with a body that gives up after [_idle] of silence:
/// one [TimeoutException], then the end, which also cancels the download.
class _IdleTimedResponse implements FileServiceResponse {
  _IdleTimedResponse(this._inner, this._idle);

  final FileServiceResponse _inner;
  final Duration _idle;

  @override
  late final Stream<List<int>> content = _inner.content.timeout(
    _idle,
    onTimeout: (sink) {
      sink.addError(
          TimeoutException('The download stopped before its end', _idle));
      sink.close();
    },
  );

  @override
  int? get contentLength => _inner.contentLength;

  @override
  int get statusCode => _inner.statusCode;

  @override
  DateTime get validTill => _inner.validTill;

  @override
  String? get eTag => _inner.eTag;

  @override
  String get fileExtension => _inner.fileExtension;
}

/// News pictures (the source sites' own files). Apart from the default image
/// cache, which holds the anime posters and manga covers.
final CacheManager newsImageCache = CacheManager(Config(
  'surajNewsImages',
  stalePeriod: const Duration(days: 14),
  maxNrOfCacheObjects: 200,
  fileService: TimedFileService(),
));

/// Wallpaper thumbnails and video posters. Apart from news, so a slow news
/// host cannot hold up wallpaper tiles, or the other way round.
final CacheManager wallpaperImageCache = CacheManager(Config(
  'surajWallpaperImages',
  stalePeriod: const Duration(days: 14),
  maxNrOfCacheObjects: 400,
  fileService: TimedFileService(),
));

// Full-size wallpaper files are not in a CacheManager: see
// `WallpaperOriginals` in wallpaper_originals.dart.

/// Which image cache a `ContentImage` loads through.
enum ContentCache {
  news,
  wallpapers;

  CacheManager get manager => switch (this) {
        ContentCache.news => newsImageCache,
        ContentCache.wallpapers => wallpaperImageCache,
      };
}
