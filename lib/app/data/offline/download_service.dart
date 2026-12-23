import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/data/offline/offline_media_server.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/data/offline/offline_play_failure.dart';
import 'package:suraj_anime/app/data/offline/pinned_http_client.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart'
    show preferredAudioLanguage, sessionAudioPick;
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_hidden.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Removes [dir] and everything under it, treating "already gone" as done.
///
/// The `exists()` check alone was not enough. A recursive delete walks the
/// tree, and a segment writer that has not fully stopped can remove a file
/// mid-walk, so dart:io throws PathNotFoundException for a path the caller
/// wanted gone anyway — 56 fatals a week, all of them raised from "Delete
/// all" on a download the user was already watching disappear. Absent is the
/// state this asked for, so absent is success.
Future<void> deleteDirIfPresent(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException catch (e, s) {
    // PathNotFoundException is the common case and is simply success. The
    // wider catch is for the rest of the family: the loopback server can still
    // be streaming a segment out of this directory, and a busy or locked file
    // throws a plain FileSystemException from the same call. Every caller here
    // is an async UI callback with no catch of its own, so that reached
    // `PlatformDispatcher.onError` as a *fatal* crash -- with no stack, since
    // it arrived across an async gap. The user asked for this to be gone; it
    // is gone or it is going.
    recordNonFatal(e, s, what: 'Deleting the download directory ${dir.path}');
  }
}

/// Whether [error], from asking a catalogue about a title, reads as "there
/// is no network" rather than "this title could not answer": the request
/// never connected, or ran out of time. A refusal the server itself sent
/// (a 404 for a path it no longer has), or an answer that could not be
/// read, is the title's own.
bool adultAskLooksOffline(Object error) {
  if (error is TimeoutException ||
      error is SocketException ||
      error is HandshakeException) {
    return true;
  }
  if (error is! DioException) return false;
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.connectionError:
      return true;
    case DioExceptionType.unknown:
      final cause = error.error;
      return cause is SocketException ||
          cause is HandshakeException ||
          cause is TimeoutException;
    case DioExceptionType.badCertificate:
    case DioExceptionType.badResponse:
    case DioExceptionType.cancel:
      return false;
  }
}

/// The subtitle file a download keeps beside its video, when it has one. The
/// offline player looks for exactly this name ([DownloadService.subtitlePathFor]).
const offlineSubtitleFile = 'subtitles.vtt';

/// Everything a queued download needs to (re)start from nothing but disk:
/// the embed URL re-signs itself via do=getVideo, so no media URL is stored.
///
/// A Sub/Dub download ([source] `anikoto`) stores no media URL either: its
/// run asks the API's `/watch` for [episodeId] and [streamType] again, and
/// [embedUrl] only says which of the listed servers it was started from.
class DownloadManifest {
  final String embedUrl;
  final String referer;
  final String resolution; // variant NAME, e.g. "480p"
  final String audioLang; // '' when the master has no audio renditions
  final String audioName;

  /// '' for the Hindi (fireplayer) path; [anikotoManifestSource] for Sub/Dub.
  final String source;

  /// Sub/Dub only: the API's episode id and `/watch` type (softsub or dub).
  final String episodeId;
  final String streamType;

  const DownloadManifest({
    required this.embedUrl,
    required this.referer,
    required this.resolution,
    required this.audioLang,
    required this.audioName,
    this.source = '',
    this.episodeId = '',
    this.streamType = '',
  });

  /// A Sub/Dub download of [episodeId] from [server], at the rung labelled
  /// [resolution]. Its one audio track is the server's group.
  factory DownloadManifest.anikoto({
    required Server server,
    required String episodeId,
    required String resolution,
  }) =>
      DownloadManifest(
        embedUrl: server.serverId,
        referer: anikotoMediaHeaders(server)['Referer'] ?? '',
        resolution: resolution,
        audioLang: '',
        audioName: anikotoAudioName(server.type),
        source: anikotoManifestSource,
        episodeId: episodeId,
        streamType: anikotoWatchType(server.type),
      );

  bool get isAnikoto => source == anikotoManifestSource;

  // The Sub/Dub keys are written only when set, so a Hindi manifest stays
  // what every earlier version wrote and reads.
  Map<String, dynamic> toJson() => {
        'embedUrl': embedUrl,
        'referer': referer,
        'resolution': resolution,
        'audioLang': audioLang,
        'audioName': audioName,
        if (source.isNotEmpty) 'source': source,
        if (episodeId.isNotEmpty) 'episodeId': episodeId,
        if (streamType.isNotEmpty) 'streamType': streamType,
      };

  factory DownloadManifest.fromJson(Map<String, dynamic> json) =>
      DownloadManifest(
        embedUrl: json['embedUrl'] as String? ?? '',
        referer: json['referer'] as String? ?? '',
        resolution: json['resolution'] as String? ?? '',
        audioLang: json['audioLang'] as String? ?? '',
        audioName: json['audioName'] as String? ?? '',
        source: json['source'] as String? ?? '',
        episodeId: json['episodeId'] as String? ?? '',
        streamType: json['streamType'] as String? ?? '',
      );
}

class _Paused implements Exception {}

/// One segment to fetch, in the combined video+audio work queue.
class _SegmentTask {
  final String prefix; // 'v' or 'a'
  final int index;
  final Uri url;
  const _SegmentTask(this.prefix, this.index, this.url);
}

/// Owns the offline downloads: queue, disk layout, index, loopback server.
///
/// Registered permanent in InitialBinding — an active download must survive
/// navigation. All state lives under `<appDocs>/downloads/<key>/`; the
/// GetStorage index (`downloads_v1`) is only a fast mirror, rebuilt from the
/// per-directory `item.json` files on every launch (see [normalizeDiskIndex]
/// for why disk wins).
class DownloadService extends GetxService {
  static const _indexKey = 'downloads_v1';

  // Segments are spread across ~5 CDN hosts, so 12 in flight is ~2-3 per host
  // — enough to hide per-request latency without hammering any one host. The
  // dio HttpClient pools/keeps connections alive, so these reuse sockets.
  static const _segmentConcurrency = 12;

  // Every Sub/Dub segment seen (2026-12-14) is on ONE host, so the fireplayer
  // figure would put 12 requests on it at once. Half of that is still plenty
  // to hide the latency.
  static const _anikotoSegmentConcurrency = 6;

  /// How long the Sub/Dub question before the ad may take, start to finish:
  /// the master, a media playlist and the first bytes of a segment.
  static const anikotoProbeBudget = Duration(seconds: 25);

  final items = <DownloadItem>[].obs;

  /// key → 0..1 for the active download (absent when idle).
  final progress = <String, double>{}.obs;

  /// Key currently open in the offline player; deleting it must close the
  /// player first. The player registers itself here.
  String? playingKey;
  void Function()? onPlayingDeleted;

  /// [dio] is for tests; the app uses the default.
  ///
  /// The default connects through [newPinnedHttpClient]. The stream link is
  /// signed for the IP family it was asked over, and the lookup, the
  /// playlists and the segments of one download are many connections: on a
  /// plain client any of them could leave over the other family.
  DownloadService({Dio? dio})
      : _dio = dio ??
            (Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
            ))
              ..httpClientAdapter =
                  IOHttpClientAdapter(createHttpClient: newPinnedHttpClient));

  final _storage = GetStorage();
  final Dio _dio;

  /// The client every request of a download goes through, so a test can pin
  /// what the default one is made of.
  @visibleForTesting
  Dio get client => _dio;

  /// Asks the Sub/Dub API for one group of an episode's servers, afresh: a
  /// run starts from this, never from a stored media URL. A field so a test
  /// can stand in for the API.
  Future<List<Server>> Function(String episodeId, String type) anikotoWatch =
      _watchFromCatalogue;

  static Future<List<Server>> _watchFromCatalogue(
      String episodeId, String type) {
    final source = Get.find<Catalogue>().sourceById(CatalogueId.anikoto);
    if (source is! AnikotoSource) {
      throw StateError('the anikoto catalogue is not an AnikotoSource');
    }
    return source.watchServers(episodeId, type);
  }

  /// Whether a download is closed to this viewer: an 18+ title while 18+
  /// mode is off ([downloadLocked]). Such a download is neither queued nor
  /// resumed, and the queue passes over it. A field so a test can decide.
  bool Function(DownloadItem item) isLocked = downloadLocked;

  Worker? _adultModeWorker;
  Worker? _adultTitlesWorker;

  /// Whether the title at [detailUrl] is 18+, from its own catalogue's
  /// details (which also records an 18+ answer in the known set). Throws
  /// when the catalogue did not answer. A field so a test can answer.
  Future<bool> Function(String detailUrl) adultOf = _adultFromCatalogue;

  static Future<bool> _adultFromCatalogue(String detailUrl) async {
    final anime = (await Get.find<Catalogue>()
            .sourceForDetailUrl(detailUrl)
            .details(detailUrl))
        .anime;
    // A body that names no title is an error answer, not a title that is
    // not 18+: it must not be written down as "not 18+".
    if (!anime.isAdult && anime.title.trim().isEmpty) {
      throw StateError('the details answer names no title');
    }
    return anime.isAdult;
  }

  /// How long one title's answer to [adultOf] may take.
  static const adultAskBudget = Duration(seconds: 8);

  /// The titles being asked about right now, so two askers share one request.
  final _adultAsks = <String, Future<bool?>>{};

  /// The titles asked about this launch that did not answer, by title key:
  /// true where the failure read as "no network" ([adultAskLooksOffline]),
  /// false where the network answered and the title could not (a path the
  /// catalogue no longer serves). An answer takes the title out again.
  final _adultMisses = <String, bool>{};

  /// How many titles in a row may fail the way a dead network fails before
  /// a round of [backfillAdultFlags] gives up. One is not enough: a single
  /// title whose request hangs would end the round for all the others.
  static const adultBackfillNetworkMisses = 2;

  /// The titles a viewer has waited on this launch, in front of a spinner,
  /// without an answer coming ([adultWaitedInVain]), by title key.
  final _adultWaits = <String>{};

  /// Whether waiting for [learnAdult] before playing a file of the title at
  /// [detailUrl] has already shown itself to be for nothing this launch:
  /// the catalogue itself could not answer for the title (its path is gone),
  /// or a viewer has waited on it once and no answer came.
  ///
  /// A miss that read as "no network" and that nobody waited on does not
  /// count: the launch round asks in the background, on whatever connection
  /// the phone had in its first seconds, and a title it could not reach then
  /// is still worth one wait when its episode is opened.
  bool adultAskedInVain(String detailUrl) {
    final title = adultTitleKey(detailUrl);
    return _adultMisses[title] == false || _adultWaits.contains(title);
  }

  /// A viewer waited for [learnAdult] on the title at [detailUrl] and no
  /// answer came in time: the next open of it this launch does not wait
  /// again ([adultAskedInVain]). An answer takes the title out again.
  void adultWaitedInVain(String detailUrl) {
    final title = adultTitleKey(detailUrl);
    if (title.isNotEmpty) _adultWaits.add(title);
  }

  /// The launch-time disk scan; what is learned about a download is written
  /// only after it, or the scan would put the older copy back.
  Future<void> _scanned = Future<void>.value();

  /// The round of [backfillAdultFlags] that is running, shared by whoever
  /// asks for one meanwhile.
  Future<void>? _backfill;

  /// The least time between two rounds started because the app came back on
  /// screen ([backfillAdultFlagsOnResume]).
  static const adultBackfillRetryGap = Duration(minutes: 1);

  /// When the last round of [backfillAdultFlags] was started.
  DateTime? _backfillStarted;

  /// The clock [adultBackfillRetryGap] is measured on. A field so a test
  /// can move it.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  OnAppResume? _resumeWatch;

  /// How long a subtitle file may take. Subtitles are best effort and are
  /// never allowed to hold the video up.
  Duration subtitleTimeout = const Duration(seconds: 8);

  /// When set, a run fetches only this many segments and stops there, the
  /// download left unfinished: the live test saves the first few segments
  /// of a real episode through this engine without pulling the whole file.
  @visibleForTesting
  int? segmentLimitForTest;

  Directory? _root;
  OfflineMediaServer? _server;
  String? _activeKey;
  bool _pauseRequested = false;

  /// Whether a download is running right now. The players check this before
  /// releasing the shared wakelock on close (see wakelock_policy.dart).
  bool get isDownloadActive => _activeKey != null;

  Future<Directory> get _downloadsRoot async {
    final existing = _root;
    if (existing != null) return existing;
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}${Platform.pathSeparator}downloads');
    await root.create(recursive: true);
    _root = root;
    return root;
  }

  @override
  void onInit() {
    super.onInit();
    // Fast path: show whatever the index remembers, normalized, immediately;
    // the disk scan corrects it moments later.
    final cached = _storage.read<List>(_indexKey);
    if (cached != null) {
      items.assignAll(normalizeDiskIndex(cached
          .whereType<Map>()
          .map((e) => DownloadItem.fromJson(Map<String, dynamic>.from(e)))
          .toList()));
    }
    // Fire-and-forget, and it walks the whole downloads tree on every single
    // launch: a directory the OS removed under us, or an app-documents path we
    // cannot read, threw into a future nobody was holding.
    _scanned = _rebuildFromDisk().catchError((Object e, StackTrace s) {
      recordNonFatal(e, s, what: 'Rebuilding the download index from disk');
    });
    // Downloads kept from before the app knew which titles are 18+: ask now,
    // and again whenever the network comes back or the app comes back on
    // screen, until each one says.
    unawaited(backfillAdultFlags());
    _resumeWatch = OnAppResume(backfillAdultFlagsOnResume);
    // 18+ mode turned on: whatever the queue was passing over may run now.
    // Turned off: what is queued or running for an 18+ title is paused.
    final titles = AdultTitles.loaded;
    if (titles != null) {
      // The same when the title itself becomes known as 18+: its row has
      // left the lists, so there is no pause button for it any more.
      _adultTitlesWorker =
          ever<int>(titles.revision, (_) => unawaited(pauseLocked()));
    }
    final mode = AdultMode.loaded;
    if (mode != null) {
      _adultModeWorker = ever<bool>(mode.enabled, (on) {
        if (on) {
          _pump();
        } else {
          unawaited(pauseLocked());
        }
      });
    }
  }

  /// Pauses every download that is closed to this viewer ([isLocked]) and
  /// still has work to do: the one being fetched or written, and those
  /// waiting in the queue. Nothing is deleted, and a finished download is
  /// left alone; each one is resumed by hand once 18+ mode is on again.
  Future<void> pauseLocked() async {
    final keys = [
      for (final item in items)
        if (isLocked(item) &&
            (item.status == DownloadStatus.queued ||
                item.status == DownloadStatus.fetching ||
                item.status == DownloadStatus.downloading))
          item.key,
    ];
    for (final key in keys) {
      await pause(key);
    }
  }

  /// Learns whether the title at [detailUrl] is 18+ and writes the answer
  /// on every download of that title that does not say yet (one made before
  /// the flag existed). The answer is kept with the download, in `item.json`
  /// and the index, because the files outlive everything else the app knows
  /// about the title. Null when the catalogue did not answer in
  /// [adultAskBudget]: the downloads stay unanswered and are asked again.
  Future<bool?> learnAdult(String detailUrl) {
    final title = adultTitleKey(detailUrl);
    if (title.isEmpty) return Future<bool?>.value();
    // A block, not an arrow: `remove` hands back the future being waited on,
    // and whenComplete would wait for it in turn, for ever.
    return _adultAsks[title] ??= _learnAdult(title, detailUrl).whenComplete(() {
      _adultAsks.remove(title);
    });
  }

  Future<bool?> _learnAdult(String title, String detailUrl) async {
    final bool adult;
    try {
      adult = await adultOf(detailUrl).timeout(adultAskBudget);
      await _scanned;
    } catch (e) {
      _adultMisses[title] = adultAskLooksOffline(e);
      return null;
    }
    _adultMisses.remove(title);
    _adultWaits.remove(title);
    final stamped = <String>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.adultKnown || adultTitleKey(item.animeDetailUrl) != title) {
        continue;
      }
      items[i] = item.copyWith(isAdult: adult);
      stamped.add(item.key);
    }
    if (stamped.isEmpty) return adult;
    _saveIndex();
    for (final key in stamped) {
      try {
        await _writeItemJson(key);
      } catch (e, s) {
        recordNonFatal(e, s, what: 'Saving the 18+ flag of $key');
      }
    }
    // One of them may be queued or running for a title that is closed.
    if (adult) unawaited(pauseLocked());
    return adult;
  }

  /// Asks, one title at a time, about every download that does not say
  /// whether its title is 18+. Until a download says, only the known set can
  /// close it, and that set does not cover Sub/Dub titles nor survive a
  /// cleared app storage. Run at launch, when the network comes back and
  /// when the app comes back on screen ([backfillAdultFlagsOnResume]); with
  /// nothing left to ask it does nothing.
  ///
  /// A title that cannot answer (its path is gone from the catalogue, its
  /// details come back unusable) is passed over and the round goes on: it
  /// must not keep every title behind it from being asked, launch after
  /// launch. The round ends early only when the network is the problem: it
  /// is known to be down, or [adultBackfillNetworkMisses] titles in a row
  /// failed the way a dead connection fails.
  Future<void> backfillAdultFlags() {
    final running = _backfill;
    if (running != null) return running;
    _backfillStarted = clock();
    return _backfill = _backfillAdultFlags().whenComplete(() {
      _backfill = null;
    });
  }

  /// The app is back on screen: another round of [backfillAdultFlags], when
  /// one could still learn something and the last one was started at least
  /// [adultBackfillRetryGap] ago.
  ///
  /// The network coming back starts a round too, but only when the app had
  /// seen it go down. A launch on a connection too slow to answer never
  /// does: the round gives up after a couple of titles, the connection
  /// recovers, and without this nothing would ask again until the next
  /// launch.
  ///
  /// A title the catalogue itself could not answer for is not worth a round
  /// of its own; it is asked again with the others, and at the next launch.
  void backfillAdultFlagsOnResume() {
    if (isClosed || OfflineModeService.noNetwork) return;
    final worthAsking = items.any((item) {
      if (item.adultKnown) return false;
      final title = adultTitleKey(item.animeDetailUrl);
      return title.isNotEmpty && _adultMisses[title] != false;
    });
    if (!worthAsking) return;
    final last = _backfillStarted;
    if (last != null && clock().difference(last) < adultBackfillRetryGap) {
      return;
    }
    unawaited(backfillAdultFlags());
  }

  Future<void> _backfillAdultFlags() async {
    await _scanned;
    final titles = <String, String>{
      for (final item in items)
        if (!item.adultKnown && adultTitleKey(item.animeDetailUrl).isNotEmpty)
          adultTitleKey(item.animeDetailUrl): item.animeDetailUrl,
    };
    // Titles that did not answer earlier this launch are asked last, so the
    // ones never asked yet do not wait behind them.
    final order = [
      for (final title in titles.keys)
        if (!_adultMisses.containsKey(title)) title,
      for (final title in titles.keys)
        if (_adultMisses.containsKey(title)) title,
    ];
    var networkMisses = 0;
    for (final title in order) {
      if (isClosed || OfflineModeService.noNetwork) return;
      if (await learnAdult(titles[title]!) != null) {
        networkMisses = 0;
        continue;
      }
      // The network answered and this title could not: on to the next.
      if (_adultMisses[title] != true) {
        networkMisses = 0;
        continue;
      }
      if (++networkMisses >= adultBackfillNetworkMisses) return;
    }
  }

  @override
  void onClose() {
    _resumeWatch?.stop();
    _adultModeWorker?.dispose();
    _adultTitlesWorker?.dispose();
    _server?.stop();
    super.onClose();
  }

  // ---------------------------------------------------------------- queries

  DownloadItem? itemFor(String episodeLink) {
    final key = downloadKeyFromEpisodeLink(episodeLink);
    return items.firstWhereOrNull((i) => i.key == key);
  }

  int get totalBytesUsed => items.fold(0, (sum, i) => sum + i.totalBytes);

  /// The next downloaded episode to auto-play after [current], or null.
  DownloadItem? nextDownloadedAfter(DownloadItem current) =>
      nextDownloadedAfterIn(current, items);

  // ------------------------------------------------ offline watch progress

  static const _watchPosPrefix = 'dlpos_';

  /// Reactive bump so home shelves re-read positions when playback advances.
  final watchProgressRev = 0.obs;

  /// Set once a downloaded episode has been played to the end. Kept apart
  /// from the watch history, which both players write when an episode
  /// STARTS: read as "watched", that marked every episode ever opened as
  /// finished on the offline Downloads list.
  static const _watchedEndPrefix = 'dlend_';

  /// Remembers where the viewer left off in a downloaded episode.
  void saveWatchPosition(String key, int positionMs, int durationMs) {
    if (durationMs <= 0) return;
    // Finished (or good as finished): clear so it drops out of "continue",
    // and remember that it was finished.
    if (positionMs >= durationMs - 5000) {
      _storage.remove('$_watchPosPrefix$key');
      if (_storage.read('$_watchedEndPrefix$key') != true) {
        _storage.write('$_watchedEndPrefix$key', true);
      }
    } else {
      _storage
          .write('$_watchPosPrefix$key', {'p': positionMs, 'd': durationMs});
    }
    watchProgressRev.value++;
  }

  ({int position, int duration})? watchPosition(String key) {
    final v = _storage.read('$_watchPosPrefix$key');
    if (v is Map) {
      return (
        position: (v['p'] as num?)?.toInt() ?? 0,
        duration: (v['d'] as num?)?.toInt() ?? 0,
      );
    }
    return null;
  }

  /// Whether this download has been played to the end: within 5 s of it,
  /// the same rule that drops it out of "continue" ([saveWatchPosition]).
  /// Opening an episode, downloading it or unlocking it does not count.
  bool watchedToEnd(String key) =>
      _storage.read('$_watchedEndPrefix$key') == true;

  /// 0..1 watched fraction for a downloaded episode (0 when unstarted).
  double watchFraction(String key) {
    final v = watchPosition(key);
    if (v == null || v.duration <= 0) return 0;
    return (v.position / v.duration).clamp(0.0, 1.0);
  }

  /// Path to a download's bundled subtitle file, or null when it has none.
  /// A Sub download keeps its English track here ([_syncSubtitles]); Hindi
  /// and Dub downloads have none.
  Future<String?> subtitlePathFor(String key) async {
    final dir = await _dirFor(key);
    final f = File('${dir.path}${Platform.pathSeparator}$offlineSubtitleFile');
    return await f.exists() ? f.path : null;
  }

  /// Master parse for the quality/language picker. Network — may throw.
  Future<({HlsMaster master, double durationSeconds})> probe(
      String embedUrl) async {
    final video = await fetchVideo(_dio, embedUrl);
    final link = video.securedLink;
    if (link == null) throw UnsupportedPlaylist('host declined getVideo');
    final masterUri = Uri.parse(link);
    final headers = fireplayerMediaHeaders(embedUrl);
    final master = HlsMaster.parse(await _text(masterUri, headers), masterUri);
    if (master.variants.isEmpty) {
      throw UnsupportedPlaylist('master has no variants');
    }
    // Rough duration for the size hint, from the first variant's playlist.
    double duration = 0;
    try {
      final media = HlsMedia.parse(
          await _text(master.variants.first.uri, headers),
          master.variants.first.uri);
      duration = media.durations.fold(0.0, (a, b) => a + b);
    } catch (_) {
      // Size hint only — the picker just omits it.
    }
    return (master: master, durationSeconds: duration);
  }

  /// [probe]'s counterpart for a Sub/Dub [server] (the one on screen, fresh
  /// from `/watch`): what the quality sheet is opened with.
  ///
  /// Asked BEFORE the download ad, and it proves the video is there rather
  /// than that a playlist is: the smallest rung's media playlist must list
  /// segments, every address must be https on the open internet, and the
  /// first bytes of the first segment must be MPEG-TS. Bounded by
  /// [anikotoProbeBudget] as a whole.
  ///
  /// Throws [UnsupportedPlaylist] when the answer is about the episode (not
  /// on this server), anything else when the host could not be reached.
  Future<({HlsMaster master, double durationSeconds})> probeAnikoto(
          Server server) =>
      _probeAnikoto(server).timeout(anikotoProbeBudget);

  Future<({HlsMaster master, double durationSeconds})> _probeAnikoto(
      Server server) async {
    final stream = anikotoStreamOf([server],
        embedUrl: server.serverId, wantSubtitles: false);
    final master = HlsMaster.parse(
        await _text(stream.master, stream.headers), stream.master);
    _checkAnikotoMaster(master);
    final smallest = [...master.variants]
      ..sort((a, b) => a.bandwidth.compareTo(b.bandwidth));
    final media = HlsMedia.parse(
        await _text(smallest.first.uri, stream.headers), smallest.first.uri);
    _checkAnikotoMedia(media);

    // Ten packets are enough to see TS, after an image header if there is
    // one. A host that ignores Range sends the whole segment: also fine.
    final response = await _dio.getUri<List<int>>(
      media.segments.first,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {...stream.headers, 'Range': 'bytes=0-2047'},
        validateStatus: (s) => s == 200 || s == 206,
      ),
    );
    if (tsSyncOffset(response.data ?? const []) < 0) {
      throw UnsupportedPlaylist('the first segment is not video');
    }
    final duration = media.durations.fold(0.0, (a, b) => a + b);
    return (master: master, durationSeconds: duration);
  }

  void _checkAnikotoMaster(HlsMaster master) {
    if (master.variants.isEmpty) {
      throw UnsupportedPlaylist('master has no variants');
    }
    if (!master.variants.every((v) => streamUrlAllowed(v.uri))) {
      throw UnsupportedPlaylist('a variant is not on the open internet');
    }
  }

  void _checkAnikotoMedia(HlsMedia media) {
    if (media.segments.isEmpty) {
      throw UnsupportedPlaylist('the media playlist lists no segment');
    }
    if (!media.segments.every(streamUrlAllowed)) {
      throw UnsupportedPlaylist('a segment is not on the open internet');
    }
  }

  // ---------------------------------------------------------------- actions

  /// Queues [item]. Does nothing for a download that is closed to this
  /// viewer ([isLocked]); the pages that offer downloads say why before
  /// they get here.
  Future<void> enqueue({
    required DownloadItem item,
    required DownloadManifest manifest,
  }) async {
    if (isLocked(item)) return;
    final existing = items.firstWhereOrNull((i) => i.key == item.key);
    if (existing != null &&
        existing.status != DownloadStatus.failed &&
        existing.status != DownloadStatus.paused) {
      return; // active, queued, or already done — nothing to do
    }
    final DownloadItem queued;
    try {
      final dir = await _dirFor(item.key);
      await dir.create(recursive: true);
      await File('${dir.path}${Platform.pathSeparator}manifest.json')
          .writeAsString(jsonEncode(manifest.toJson()));
      queued = item.copyWith(
          status: DownloadStatus.queued, clearFailReason: true);
      _upsert(queued);
      await _writeItemJson(queued.key);
    } catch (e, s) {
      // A full disk or a storage volume that went away. `_pump` already turns
      // this into a readable fail reason once a download is running; before
      // that, the same throw was an unhandled async error from a button press.
      recordNonFatal(e, s, what: 'Queueing the download ${item.key}');
      _upsert(item.copyWith(
          status: DownloadStatus.failed, failReason: classifyFailure(e)));
      return;
    }
    _pump();
  }

  Future<void> pause(String key) async {
    if (_activeKey == key) {
      _pauseRequested = true;
    } else {
      final item = items.firstWhereOrNull((i) => i.key == key);
      if (item != null && item.status == DownloadStatus.queued) {
        await _setStatus(key, DownloadStatus.paused);
      }
    }
  }

  /// Puts a paused or failed download back in the queue; one that is closed
  /// to this viewer ([isLocked]) stays as it is.
  Future<void> resume(String key) async {
    final item = items.firstWhereOrNull((i) => i.key == key);
    if (item == null || isLocked(item)) return;
    if (item.status == DownloadStatus.paused ||
        item.status == DownloadStatus.failed) {
      await _setStatus(key, DownloadStatus.queued, clearFailReason: true);
      _pump();
    }
  }

  Future<void> delete(String key) async {
    if (playingKey == key) onPlayingDeleted?.call();
    if (_activeKey == key) {
      _pauseRequested = true;
      // Give the segment loop a beat to notice before the files vanish.
      while (_activeKey == key) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    await deleteDirIfPresent(await _dirFor(key));
    items.removeWhere((i) => i.key == key);
    progress.remove(key);
    _storage.remove('$_watchPosPrefix$key');
    _storage.remove('$_watchedEndPrefix$key');
    _saveIndex();
  }

  /// The files [key] cannot start playing without that are not on the
  /// device; empty when it has them. Asked before the player is, so "the
  /// files are gone" is said as that and not as a player error.
  Future<List<String>> missingPlaybackFiles(String key) async =>
      missingOfflineFiles(await _dirFor(key));

  /// Playback URL for a finished download; starts the loopback server on
  /// first use.
  Future<Uri> playbackUrl(String key) async {
    var server = _server;
    if (server == null || !server.isRunning) {
      server = OfflineMediaServer(await _downloadsRoot);
      await server.start();
      _server = server;
    }
    return server.playbackUrl(key);
  }

  // ----------------------------------------------------------------- engine

  Future<void> _pump() async {
    if (_activeKey != null) return;
    // A queued download of a title that has since been locked waits where
    // it is; the rest of the queue goes on past it.
    final next = items.firstWhereOrNull(
        (i) => i.status == DownloadStatus.queued && !isLocked(i));
    if (next == null) {
      _updateWakelock(false);
      return;
    }
    _activeKey = next.key;
    _pauseRequested = false;
    _updateWakelock(true);
    try {
      await _download(next.key);
    } catch (e) {
      if (e is _Paused) {
        await _setStatus(next.key, DownloadStatus.paused);
      } else {
        await _setStatus(next.key, DownloadStatus.failed,
            failReason: classifyFailure(e));
      }
    } finally {
      _activeKey = null;
      progress.remove(next.key);
      _pump(); // next in queue, or wakelock off
    }
  }

  /// Runs the download whose `manifest.json` is already in [key]'s directory,
  /// without the queue or the wakelock around it.
  @visibleForTesting
  Future<void> downloadForTest(String key) => _download(key);

  Future<void> _download(String key) async {
    final dir = await _dirFor(key);
    final manifest = DownloadManifest.fromJson(jsonDecode(
        await File('${dir.path}${Platform.pathSeparator}manifest.json')
            .readAsString()) as Map<String, dynamic>);

    await _setStatus(key, DownloadStatus.fetching);

    // Leftover partials from a previous run are useless — only whole,
    // renamed segments count as done.
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.part')) await f.delete();
    }

    var resigned = false;
    while (true) {
      final plan = manifest.isAnikoto
          ? await _resolveAnikotoPlaylists(key, manifest, dir)
          : await _resolvePlaylists(key, manifest, dir);
      final headers = plan.headers;
      final vTotal = plan.video.segments.length;
      final aTotal = plan.audio?.segments.length ?? 0;
      await _setStatus(key, DownloadStatus.downloading,
          videoSegmentCount: vTotal,
          audioSegmentCount: aTotal,
          resolution: plan.resolution);

      // Beside the segments, never in front of them: subtitles are a side
      // file on a host of their own, and a host that is down or slow must
      // not cost the video anything. Never throws. A Dub run has none, and
      // removes any a Sub run of the same episode left. Hindi runs have no
      // subtitles and never touch the file.
      final Future<bool> subtitlesSaved = manifest.isAnikoto
          ? _syncSubtitles(dir, plan.subtitles, headers)
          : Future.value(false);

      // One queue for BOTH renditions. Audio downloads alongside video, and
      // the worker pool stays saturated to the final segment instead of
      // draining to idle at the video→audio boundary.
      final tasks = <_SegmentTask>[];
      for (var i = 0; i < vTotal; i++) {
        if (!_segmentFile(dir, 'v', i).existsSync()) {
          tasks.add(_SegmentTask('v', i, plan.video.segments[i]));
        }
      }
      if (plan.audio != null) {
        for (var i = 0; i < aTotal; i++) {
          if (!_segmentFile(dir, 'a', i).existsSync()) {
            tasks.add(_SegmentTask('a', i, plan.audio!.segments[i]));
          }
        }
      }

      final limit = segmentLimitForTest;
      if (limit != null && tasks.length > limit) {
        tasks.removeRange(limit, tasks.length);
      }

      final total = vTotal + aTotal;
      var done = total - tasks.length;
      var lastPercent = -1;
      void reportProgress() {
        final p = total == 0 ? 0.0 : done / total;
        // Only push when the whole-percent changes — 800+ Rx notifications a
        // download would otherwise thrash every Obx watching progress.
        final pct = (p * 100).floor();
        if (pct != lastPercent) {
          lastPercent = pct;
          progress[key] = p;
        }
      }

      reportProgress();
      var cursor = 0;
      Object? failure;
      Future<void> worker() async {
        while (true) {
          if (_pauseRequested) {
            failure ??= _Paused();
            return;
          }
          if (failure != null) return;
          if (cursor >= tasks.length) return;
          final t = tasks[cursor++];
          try {
            await _fetchSegment(dir, t.prefix, t.index, t.url, headers,
                mustBeTs: plan.mustBeTs);
            done++;
            reportProgress();
          } catch (e) {
            failure = e;
            return;
          }
        }
      }

      await Future.wait(List.generate(plan.concurrency, (_) => worker()));

      if (_pauseRequested) throw _Paused();
      final f = failure;
      if (f != null) {
        if (f is _Paused) throw f;
        // Signed URLs went stale mid-run: re-sign once (Sub/Dub: ask /watch
        // once more) and continue from the segments already on disk. Counts
        // must still match (checked in _resolvePlaylists) or the stale
        // rendition is wiped and restarted.
        if (f is DioException && f.response?.statusCode == 403 && !resigned) {
          resigned = true;
          continue;
        }
        throw f;
      }

      if (limit != null) {
        // The live test's stop: some segments on disk, nothing finished.
        await subtitlesSaved;
        return;
      }

      // All segments present — write the local playlists and finish.
      await File('${dir.path}${Platform.pathSeparator}video.m3u8')
          .writeAsString(rewriteMedia(plan.video, 'v'));
      if (plan.audio != null) {
        await File('${dir.path}${Platform.pathSeparator}audio.m3u8')
            .writeAsString(rewriteMedia(plan.audio!, 'a'));
      }
      await File('${dir.path}${Platform.pathSeparator}master.m3u8')
          .writeAsString(rewriteMaster(plan.variant, plan.audioRendition));

      var bytes = 0;
      await for (final f in dir.list()) {
        if (f is File && f.path.endsWith('.ts')) bytes += await f.length();
      }
      // A subtitle host that was out for a moment at the start gets one more
      // go. A done row is never run again.
      if (!await subtitlesSaved && plan.subtitles != null) {
        await _syncSubtitles(dir, plan.subtitles, headers);
      }
      await _setStatus(key, DownloadStatus.done, totalBytes: bytes);
      return;
    }
  }

  /// Re-signs and re-fetches all three playlists. Also enforces the
  /// "same segment counts" rule that makes resume safe: if the source was
  /// re-encoded since the last run, existing segments are invalid — wipe
  /// that rendition and start it over.
  Future<_DownloadPlan> _resolvePlaylists(
      String key, DownloadManifest manifest, Directory dir) async {
    final headers = fireplayerMediaHeaders(manifest.embedUrl);
    final video = await fetchVideo(_dio, manifest.embedUrl);
    final link = video.securedLink;
    if (link == null) throw UnsupportedPlaylist('host declined getVideo');
    final masterUri = Uri.parse(link);
    final master = HlsMaster.parse(await _text(masterUri, headers), masterUri);

    final variant = master.variants
            .firstWhereOrNull((v) => v.name == manifest.resolution) ??
        master.variants.first;
    final audioRendition = manifest.audioLang.isEmpty
        ? null
        : master.audios.firstWhereOrNull((a) => a.lang == manifest.audioLang) ??
            pickDefaultAudio(master.audios,
                preferredLanguage: preferredAudioLanguage,
                handPick: sessionAudioPick);

    final videoMedia =
        HlsMedia.parse(await _text(variant.uri, headers), variant.uri);
    final audioMedia = audioRendition == null
        ? null
        : HlsMedia.parse(
            await _text(audioRendition.uri, headers), audioRendition.uri);

    final item = items.firstWhereOrNull((i) => i.key == key);
    if (item != null && item.videoSegmentCount > 0) {
      if (item.videoSegmentCount != videoMedia.segments.length) {
        await _wipeRendition(dir, 'v');
      }
      if (audioMedia != null &&
          item.audioSegmentCount > 0 &&
          item.audioSegmentCount != audioMedia.segments.length) {
        await _wipeRendition(dir, 'a');
      }
    }

    return _DownloadPlan(
      variant: variant,
      audioRendition: audioRendition,
      video: videoMedia,
      audio: audioMedia,
      headers: headers,
      concurrency: _segmentConcurrency,
    );
  }

  /// A Sub/Dub run's plan: `/watch` is asked again for the episode (no media
  /// URL is ever stored), the stream it names is read, and every address in
  /// it is held to https on the open internet. Same resume rule as
  /// [_resolvePlaylists], with the rung compared too: a run that had to fall
  /// back to another rung must not keep the old rung's segments, even when
  /// the two are cut into the same number of segments.
  Future<_DownloadPlan> _resolveAnikotoPlaylists(
      String key, DownloadManifest manifest, Directory dir) async {
    final servers =
        await anikotoWatch(manifest.episodeId, manifest.streamType);
    final stream = anikotoStreamOf(servers,
        embedUrl: manifest.embedUrl,
        wantSubtitles: manifest.streamType != 'dub');
    final master = HlsMaster.parse(
        await _text(stream.master, stream.headers), stream.master);
    _checkAnikotoMaster(master);
    final variant = pickVariantByLabel(master.variants, manifest.resolution);
    final resolution = variantLabel(variant);
    final videoMedia = HlsMedia.parse(
        await _text(variant.uri, stream.headers), variant.uri);
    _checkAnikotoMedia(videoMedia);

    final item = items.firstWhereOrNull((i) => i.key == key);
    if (item != null &&
        item.videoSegmentCount > 0 &&
        (item.videoSegmentCount != videoMedia.segments.length ||
            item.resolution != resolution)) {
      await _wipeRendition(dir, 'v');
    }

    return _DownloadPlan(
      variant: variant,
      audioRendition: null,
      video: videoMedia,
      audio: null,
      headers: stream.headers,
      concurrency: _anikotoSegmentConcurrency,
      mustBeTs: true,
      resolution: resolution,
      subtitles: stream.subtitles,
    );
  }

  /// Brings the subtitle file beside a download in line with [track]: saved
  /// when the stream has one and the download has none yet, removed when the
  /// stream has none (a Dub run of an episode a Sub run once started must not
  /// keep the Sub's subtitles). True when the download now has the file.
  ///
  /// Best effort, and NEVER throws: a subtitle host that is down, slow,
  /// refusing, or a body that is not WebVTT, leaves the download without the
  /// file -- asked again at the end of the run and on any later run. The
  /// video is never failed or held for it. Bounded by [subtitleTimeout].
  Future<bool> _syncSubtitles(
      Directory dir, Uri? track, Map<String, String> headers) async {
    final file =
        File('${dir.path}${Platform.pathSeparator}$offlineSubtitleFile');
    try {
      if (track == null) {
        if (await file.exists()) await file.delete();
        return false;
      }
      if (await file.exists()) return true;
      final cancel = CancelToken();
      final Response<String> response;
      try {
        response = await _dio
            .getUri<String>(
              track,
              cancelToken: cancel,
              options:
                  Options(responseType: ResponseType.plain, headers: headers),
            )
            .timeout(subtitleTimeout);
      } on TimeoutException {
        cancel.cancel();
        rethrow;
      }
      final text = response.data ?? '';
      if (!isWebVtt(text)) return false;
      // Written aside and renamed: a half-written file must never be read
      // as the subtitles.
      final part = File('${file.path}.part');
      await part.writeAsString(text);
      await part.rename(file.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  File _segmentFile(Directory dir, String prefix, int index) =>
      File('${dir.path}${Platform.pathSeparator}${segmentName(prefix, index)}');

  /// [mustBeTs] is set for a Sub/Dub segment. Its name and content type are
  /// disguised, so the only way to know a body is video is to look: MPEG-TS
  /// is kept from where it starts (an image header in front of it is
  /// dropped), and a body with none in it -- a block page sent with a 200 --
  /// fails the run instead of being saved as a segment that will not play.
  Future<void> _fetchSegment(Directory dir, String prefix, int index, Uri url,
      Map<String, String> headers,
      {bool mustBeTs = false}) async {
    final name = segmentName(prefix, index);
    final part = File('${dir.path}${Platform.pathSeparator}$name.part');
    var attempt = 0;
    while (true) {
      attempt++;
      try {
        final response = await _dio.getUri<List<int>>(
          url,
          options: Options(
              responseType: ResponseType.bytes,
              headers: headers,
              validateStatus: (s) => s == 200),
        );
        var bytes = response.data ?? const <int>[];
        if (mustBeTs) {
          final start = tsSyncOffset(bytes);
          if (start < 0) {
            throw NotVideoSegment(
                'segment $index is not video (${bytes.length} bytes)');
          }
          if (start > 0) bytes = bytes.sublist(start);
        }
        await part.writeAsBytes(bytes);
        await part.rename('${dir.path}${Platform.pathSeparator}$name');
        return;
      } on DioException catch (e) {
        if (e.response?.statusCode == 403) rethrow; // re-sign path
        if (attempt >= 3 || _pauseRequested) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt));
      }
    }
  }

  // ------------------------------------------------------------------ index

  Future<void> _rebuildFromDisk() async {
    final root = await _downloadsRoot;
    final found = <DownloadItem>[];
    await for (final entry in root.list()) {
      if (entry is! Directory) continue;
      final f = File('${entry.path}${Platform.pathSeparator}item.json');
      if (!await f.exists()) continue;
      try {
        found.add(DownloadItem.fromJson(
            jsonDecode(await f.readAsString()) as Map<String, dynamic>));
      } catch (_) {
        // Unreadable metadata — the directory is dead weight; ignore it here,
        // a future download of the same episode overwrites it.
      }
    }
    final next = normalizeDiskIndex(found);
    items.assignAll(next);
    // This runs on every launch and nearly always finds what the index
    // already holds; writing it back anyway encoded the whole box during
    // the first seconds of Home. Anything else (a new or missing download,
    // a changed status, an index that is not a list) is written.
    if (!sameJson([for (final item in next) item.toJson()],
        _storage.read(_indexKey))) {
      _saveIndex();
    }
  }

  /// The launch-time scan, for tests to await.
  @visibleForTesting
  Future<void> rebuildIndexFromDisk() => _rebuildFromDisk();

  void _upsert(DownloadItem item) {
    final at = items.indexWhere((i) => i.key == item.key);
    if (at >= 0) {
      items[at] = item;
    } else {
      items.insert(0, item);
    }
    _saveIndex();
  }

  Future<void> _setStatus(
    String key,
    DownloadStatus status, {
    String? failReason,
    bool clearFailReason = false,
    int? totalBytes,
    int? videoSegmentCount,
    int? audioSegmentCount,
    String? resolution,
  }) async {
    final item = items.firstWhereOrNull((i) => i.key == key);
    if (item == null) return;
    final updated = item.copyWith(
      status: status,
      failReason: failReason,
      clearFailReason: clearFailReason,
      totalBytes: totalBytes,
      videoSegmentCount: videoSegmentCount,
      audioSegmentCount: audioSegmentCount,
      resolution: resolution,
    );
    _upsert(updated);
    await _writeItemJson(key);
  }

  void _saveIndex() {
    _storage.write(_indexKey, items.map((e) => e.toJson()).toList());
  }

  /// The last write of each download's `item.json` that was asked for and
  /// has not finished, by key: the next one for that key runs behind it.
  final _itemWrites = <String, Future<void>>{};

  /// Puts [text] in [file], replacing what it held. A field so a test can
  /// watch the writes of one file take turns.
  @visibleForTesting
  Future<void> Function(File file, String text) writeItemFile =
      (file, text) => file.writeAsString(text);

  /// Writes [key]'s `item.json`, after any write of it that is still under
  /// way, from the download as [items] holds it when its turn comes.
  ///
  /// One at a time, because two writers do meet on one file: a status change
  /// from the download's own run, and the 18+ answer for its title, which
  /// lands whenever the catalogue gets round to it. Each write empties the
  /// file and fills it again, and the two texts differ in length; written
  /// together they can leave the shorter one followed by the tail of the
  /// longer. The launch scan cannot read that, and the episode is gone from
  /// Downloads with its files still on the device.
  ///
  /// From [items], not from a copy the caller holds, because that copy was
  /// made some awaits ago and may be behind by now (the download finished
  /// meanwhile): writing it would put the older status back on disk, where
  /// the next launch reads it.
  Future<void> _writeItemJson(String key) {
    final before = _itemWrites[key];
    final mine = () async {
      // An earlier write failing is its own caller's to hear about.
      if (before != null) await before.then<void>((_) {}, onError: (_) {});
      final dir = await _dirFor(key);
      if (!await dir.exists()) return;
      final live = items.firstWhereOrNull((i) => i.key == key);
      if (live == null) return;
      await writeItemFile(
          File('${dir.path}${Platform.pathSeparator}item.json'),
          jsonEncode(live.toJson()));
    }();
    _itemWrites[key] = mine;
    // Cleared by the last write only, and quietly: this branch is nobody's
    // to await, so a failure must end here and not as an unhandled error.
    mine.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_itemWrites[key], mine)) _itemWrites.remove(key);
    });
    return mine;
  }

  // ------------------------------------------------------------------ misc

  Future<Directory> _dirFor(String key) async {
    final root = await _downloadsRoot;
    return Directory('${root.path}${Platform.pathSeparator}$key');
  }

  Future<void> _wipeRendition(Directory dir, String prefix) async {
    await for (final f in dir.list()) {
      final name = f.uri.pathSegments.last;
      if (f is File && name.startsWith('${prefix}_')) await f.delete();
    }
  }

  Future<String> _text(Uri uri, Map<String, String> headers) async {
    final response = await _dio.getUri<String>(
      uri,
      options: Options(responseType: ResponseType.plain, headers: headers),
    );
    return response.data ?? '';
  }

  void _updateWakelock(bool active) {
    if (active) {
      WakelockPlus.enable();
      return;
    }
    // Never steal the wakelock from a playing video.
    if (routeHoldsPlaybackWakelock(Get.currentRoute)) return;
    WakelockPlus.disable();
  }
}

/// Routes that are playing video and own the wakelock: the watch page, the
/// party page (spec 6.1 -- same player, same lifecycle as the watch page;
/// its controller enables the lock once in `onReady` and never re-arms it)
/// and the offline player. Named by constant rather than substring so a
/// renamed or added playback route cannot silently fall out of the guard.
/// `Get.currentRoute` may carry a query string, hence `startsWith`.
bool routeHoldsPlaybackWakelock(String route) =>
    route.startsWith(Routes.WATCH_ANIME) ||
    route.startsWith(Routes.PARTY_ROOM) ||
    route.startsWith(Routes.OFFLINE_PLAYER);

class _DownloadPlan {
  final HlsVariant variant;
  final HlsAudio? audioRendition;
  final HlsMedia video;
  final HlsMedia? audio;

  /// What every playlist, segment and subtitle request of the run sends.
  final Map<String, String> headers;

  /// Segment workers: fewer for a stream whose segments are on one host.
  final int concurrency;

  /// Segment bodies are checked to be MPEG-TS before they are kept.
  final bool mustBeTs;

  /// The rung really downloaded, written back on the row; null leaves the
  /// row as it was picked (the Hindi path).
  final String? resolution;

  /// The subtitle file to keep beside the video (a Sub download only).
  final Uri? subtitles;

  const _DownloadPlan({
    required this.variant,
    required this.audioRendition,
    required this.video,
    required this.audio,
    required this.headers,
    required this.concurrency,
    this.mustBeTs = false,
    this.resolution,
    this.subtitles,
  });
}

/// The downloads as the viewer is shown them.
///
/// An extension, not members: both are plain reads of [DownloadService.items],
/// and a test's stand-in for the service gets them for free.
extension ShownDownloads on DownloadService {
  /// [items] without the episodes of a title that is closed to the viewer
  /// now ([downloadLocked]: 18+, with 18+ mode off). The pages that list
  /// downloads read this. [items] itself stays whole: it is the index of
  /// what is on disk, the queue, and what the players look an episode up
  /// in. Read in an Obx it follows the list, the mode and the known 18+ set.
  List<DownloadItem> get shownItems {
    followAdultLock();
    return downloadsShown(items);
  }

  /// How many of [items] the lists leave out ([shownItems]).
  int get hiddenCount => items.length - shownItems.length;
}
