import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/manga/reader_extras.dart';

// ---- paths -------------------------------------------------------------------
//
// A chapter's pages live at `<docs>/manga/<slug>/<chapter-slug>/<NNN>.<ext>`.
// Chapter ids are `<slug>/<chapter-slug>`: the part after the first slash
// names the folder, so the id's own slash never becomes a path separator.

/// [s] made safe as ONE path segment, injectively: an id that needed folding
/// gets `~` and a hash of the raw id, so 'a/b' and 'a_b' never share a
/// folder. Ids that are already safe (every mangabats slug) are unchanged,
/// and `~` never appears in a folded id's safe part.
String mangaDlSafeSegment(String s) {
  var safe = s.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  if (safe.isEmpty) safe = '_';
  if (safe == s) return s;
  // FNV-1a over UTF-8: stable across runs, unlike String.hashCode.
  var h = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return '$safe~${h.toRadixString(16).padLeft(8, '0')}';
}

/// The chapter-slug part of a `<slug>/<chapter-slug>` id (the whole id for
/// any other shape).
String mangaDlChapterSlug(String chapterId) {
  final i = chapterId.indexOf('/');
  return i >= 0 && i < chapterId.length - 1
      ? chapterId.substring(i + 1)
      : chapterId;
}

/// A chapter's folder relative to the documents directory.
String mangaDlChapterRelDir(String slug, String chapterId) =>
    'manga/${mangaDlSafeSegment(slug)}/'
    '${mangaDlSafeSegment(mangaDlChapterSlug(chapterId))}';

/// `000`, `001`, … — the page file name without its extension.
String mangaDlPageBase(int i) => i.toString().padLeft(3, '0');

/// Whether [b] starts like a JPEG, PNG, GIF, WebP or AVIF file. A CDN that
/// refuses a request (missing Referer, rate limit) answers with an HTML or
/// JSON body, which must never be saved as a page.
bool looksLikeImage(List<int> b) {
  bool at(int off, List<int> sig) {
    if (b.length < off + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[off + i] != sig[i]) return false;
    }
    return true;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return true; // JPEG
  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return true; // PNG
  }
  if (at(0, 'GIF87a'.codeUnits) || at(0, 'GIF89a'.codeUnits)) return true;
  if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return true;
  return at(4, 'ftyp'.codeUnits) &&
      (at(8, 'avif'.codeUnits) || at(8, 'avis'.codeUnits));
}

/// Whether the file at [f] starts like an image (see [looksLikeImage]).
bool imageFileLooksValidSync(File f) {
  try {
    final raf = f.openSync();
    try {
      return looksLikeImage(raf.readSync(16));
    } finally {
      raf.closeSync();
    }
  } catch (_) {
    return false;
  }
}

// ---- state -------------------------------------------------------------------

enum MangaDlPhase { none, queued, downloading, done, failed }

/// One chapter's download state: not downloaded, queued, downloading (with
/// [progress] 0–1), done, or failed ([error] says why).
class MangaDlState {
  final MangaDlPhase phase;
  final double progress;
  final String? error;
  const MangaDlState._(this.phase, {this.progress = 0, this.error});

  static const none = MangaDlState._(MangaDlPhase.none);
  static const queued = MangaDlState._(MangaDlPhase.queued);
  static const done = MangaDlState._(MangaDlPhase.done, progress: 1);
  factory MangaDlState.downloading(double progress) => MangaDlState._(
      MangaDlPhase.downloading,
      progress: progress.clamp(0.0, 1.0).toDouble());
  factory MangaDlState.failed([String? error]) =>
      MangaDlState._(MangaDlPhase.failed, error: error);

  bool get isNone => phase == MangaDlPhase.none;
  bool get isQueued => phase == MangaDlPhase.queued;
  bool get isDownloading => phase == MangaDlPhase.downloading;
  bool get isDone => phase == MangaDlPhase.done;
  bool get isFailed => phase == MangaDlPhase.failed;

  /// Queued or downloading.
  bool get isActive => isQueued || isDownloading;

  @override
  bool operator ==(Object other) =>
      other is MangaDlState &&
      other.phase == phase &&
      other.progress == progress &&
      other.error == error;

  @override
  int get hashCode => Object.hash(phase, progress, error);

  @override
  String toString() => 'MangaDlState(${phase.name}'
      '${isDownloading ? ' $progress' : ''}${error == null ? '' : ' $error'})';
}

/// Why a chapter failed, for the UI.
abstract final class MangaDlError {
  /// The server refused the chapter (adult / unknown upstream) or it has no
  /// pages.
  static const unavailable = 'unavailable';

  /// The chapter's page list couldn't be fetched.
  static const network = 'network';

  /// A page image couldn't be downloaded (the saved ones are kept).
  static const pages = 'pages';

  static String label(String? e) => switch (e) {
        unavailable => 'Not available',
        network => 'Couldn’t reach the server',
        pages => 'Some pages didn’t download',
        _ => 'Download failed',
      };
}

/// A downloaded (or downloading) chapter as the index keeps it.
class MangaDlChapter {
  final String id;
  final String slug;
  final String title;
  final double? number;

  /// Page file names (`000.jpg` …) once done; empty before.
  final List<String> files;
  final int bytes;
  final MangaDlState state;

  const MangaDlChapter({
    required this.id,
    required this.slug,
    required this.title,
    this.number,
    this.files = const [],
    this.bytes = 0,
    this.state = MangaDlState.queued,
  });

  MangaChapter toChapter() => MangaChapter(id, title, number: number);
}

/// One title with at least one chapter in the index.
class MangaDlTitle {
  final String slug;
  final String title;
  final String thumbnail;

  /// Oldest → newest.
  final List<MangaDlChapter> chapters;
  const MangaDlTitle({
    required this.slug,
    required this.title,
    required this.thumbnail,
    required this.chapters,
  });

  int get saved => chapters.where((c) => c.state.isDone).length;
  int get active => chapters.where((c) => c.state.isActive).length;
  int get failed => chapters.where((c) => c.state.isFailed).length;
  int get bytes => chapters.fold(0, (s, c) => s + c.bytes);
}

/// "3 chapters saved · 1 in queue · 12.4 MB".
String mangaDlSummary(MangaDlTitle t) => [
      '${t.saved} chapter${t.saved == 1 ? '' : 's'} saved',
      if (t.active > 0) '${t.active} in queue',
      if (t.failed > 0) '${t.failed} failed',
      if (t.bytes > 0) formatDlBytes(t.bytes),
    ].join(' · ');

String formatDlBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) {
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

// ---- service -----------------------------------------------------------------

/// Offline manga chapters: a queue that downloads ONE chapter at a time,
/// [imageConcurrency] page images in parallel, into
/// `<docs>/manga/<slug>/<chapter-slug>/<NNN>.<ext>`, with an index in the
/// GetStorage box [boxName].
///
/// Resumable: a page already on disk (and sniffing as an image) is never
/// fetched again, so a retry after a failure, or after the app was killed,
/// only fetches what's missing. A failed page fails the chapter but keeps
/// every page already saved.
///
/// The page list always comes from the server (`MangaApi.chapterPages`), so
/// a chapter the server refuses (adult / unavailable) fails here too. Images
/// are fetched with the CDN's `ImageHeaders` Referer.
class MangaDownloads extends GetxService {
  static const boxName = 'manga_dl';
  static const imageConcurrency = 3;

  /// Longest one request (a page image, or the chapter's page list) may
  /// take before it counts as failed. Dio's own timeouts are enforced by its
  /// HTTP adapter; this bound holds whatever the adapter does, so a stalled
  /// request can never hold the queue.
  static const defaultRequestTimeout = Duration(seconds: 45);

  /// The Dio images are fetched with: a stalled connection fails instead of
  /// waiting forever (Dio 5 has no timeouts by default). Same values as
  /// mugen_app's downloader.
  static Dio newDio() => Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ));

  /// Everything is injectable for tests; production uses the `manga_dl` box,
  /// the app documents directory, [MangaApi.chapterPages] and [newDio].
  MangaDownloads({
    GetStorage? box,
    Future<Directory> Function()? root,
    Future<List<String>> Function(String chapterId)? fetchPages,
    Dio? dio,
    Duration requestTimeout = defaultRequestTimeout,
  })  : _box = box ?? GetStorage(boxName),
        _rootOf = root ?? getApplicationDocumentsDirectory,
        _fetchPagesOverride = fetchPages,
        _dio = dio ?? newDio(),
        _requestTimeout = requestTimeout;

  final Duration _requestTimeout;

  /// Cancels the running chapter's requests ([delete] of that chapter).
  CancelToken? _token;

  final GetStorage _box;
  final Future<Directory> Function() _rootOf;
  final Future<List<String>> Function(String chapterId)? _fetchPagesOverride;
  final Dio _dio;

  Future<List<String>> _fetchPages(String id) =>
      (_fetchPagesOverride ?? Get.find<MangaApi>().chapterPages)(id);

  static const _kTitles = 'titles';
  static const _kChapters = 'chapters';

  /// slug → {slug, title, thumbnail, type, chapters: [{id,title,number}]}.
  /// The full chapter list is kept so a reader opened offline still knows
  /// its next / previous chapter.
  late final Map<String, Map<String, dynamic>> _titles;

  /// chapterId → {id, slug, title, number, state, error, files, bytes}.
  late final Map<String, Map<String, dynamic>> _chapters;

  final Map<String, Rx<MangaDlState>> _status = {};
  final List<String> _queue = [];
  final Set<String> _cancelled = {};
  String? _current;
  Completer<void>? _idle;

  /// Bumped on every index change; [titles] / [chaptersOf] read it, so an
  /// `Obx` that calls them rebuilds.
  final _rev = 0.obs;

  String? _rootPath;
  bool _rootResolved = false;

  /// Completes once the documents directory is known ([localPages] answers
  /// null before that).
  late final Future<void> ready = _resolveRoot();

  /// [ready] has completed.
  bool get isReady => _rootResolved;

  Future<void> _resolveRoot() async {
    try {
      _rootPath = (await _rootOf()).path;
    } catch (_) {
      _rootPath = null;
    }
    _rootResolved = true;
  }

  @override
  void onInit() {
    super.onInit();
    _titles = _readMap(_kTitles);
    _chapters = _readMap(_kChapters);
    ready;
    // Interrupted by the app closing: carry on where they stopped.
    final pending = [
      for (final e in _chapters.entries)
        if (e.value['state'] == 'queued' || e.value['state'] == 'downloading')
          e.key,
    ];
    for (final id in pending) {
      _chapters[id]!['state'] = 'queued';
      _queue.add(id);
    }
    if (pending.isNotEmpty) _pump();
  }

  Map<String, Map<String, dynamic>> _readMap(String key) {
    final raw = _box.read(key);
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (e.value is Map)
          e.key.toString(): Map<String, dynamic>.from(e.value as Map),
    };
  }

  void _save() {
    _box.write(_kTitles, _titles);
    _box.write(_kChapters, _chapters);
    _rev.value++;
  }

  // ---- queries ---------------------------------------------------------------

  /// The live state of [chapterId] (`none` when it isn't downloaded).
  Rx<MangaDlState> status(String chapterId) =>
      _status[chapterId] ??= _stateFromIndex(_chapters[chapterId]).obs;

  MangaDlState _stateFromIndex(Map<String, dynamic>? row) =>
      switch (row?['state']) {
        'queued' || 'downloading' => MangaDlState.queued,
        'done' => MangaDlState.done,
        'failed' => MangaDlState.failed(row?['error']?.toString()),
        _ => MangaDlState.none,
      };

  void _setStatus(String id, MangaDlState s) => status(id).value = s;

  /// The saved pages of a downloaded chapter, in reading order. Null when it
  /// isn't completely downloaded, or a saved page has gone missing (the
  /// reader then reads from the network rather than show half a chapter).
  List<File>? localPages(String chapterId) {
    final row = _chapters[chapterId];
    final root = _rootPath;
    if (row == null || row['state'] != 'done' || root == null) return null;
    final files = (row['files'] as List?)?.map((e) => '$e').toList() ?? [];
    if (files.isEmpty) return null;
    final dir = '$root/${mangaDlChapterRelDir('${row['slug']}', chapterId)}';
    final out = [for (final f in files) File('$dir/$f')];
    for (final f in out) {
      if (!f.existsSync()) return null;
    }
    return out;
  }

  /// Every title with a downloaded / queued / failed chapter, by title.
  List<MangaDlTitle> titles() {
    _rev.value;
    final bySlug = <String, List<MangaDlChapter>>{};
    for (final e in _chapters.entries) {
      final c = _chapterOf(e.key, e.value);
      (bySlug[c.slug] ??= []).add(c);
    }
    final out = [
      for (final e in bySlug.entries)
        MangaDlTitle(
          slug: e.key,
          title: '${_titles[e.key]?['title'] ?? e.key}',
          thumbnail: '${_titles[e.key]?['thumbnail'] ?? ''}',
          chapters: _ordered(e.value),
        ),
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }

  /// One title's chapters in the index, oldest first.
  List<MangaDlChapter> chaptersOf(String slug) {
    _rev.value;
    return _ordered([
      for (final e in _chapters.entries)
        if (e.value['slug'] == slug) _chapterOf(e.key, e.value),
    ]);
  }

  /// How many chapters are saved, how many are queued or downloading, and
  /// how many failed, counted from the index rows: no chapter objects, no
  /// ordering. Reads [_rev] alone, so an `Obx` on it rebuilds when a
  /// chapter changes state and not on every page of the one that is
  /// downloading.
  ({int saved, int active, int failed}) get chapterCounts => _counts();

  /// [titles] without the ones that are closed to the viewer now (marked
  /// 18+, with 18+ mode off). The pages that list downloaded manga read
  /// this; the index itself, the queue and the reader's saved pages are
  /// untouched. Read in an `Obx` it follows the index, the mode and the
  /// marks.
  List<MangaDlTitle> shownTitles() {
    followMangaAdultLock();
    return mangaShown(titles(), (t) => t.slug);
  }

  /// [chapterCounts] of the titles in [shownTitles], counted the same cheap
  /// way.
  ({int saved, int active, int failed}) get shownChapterCounts {
    followMangaAdultLock();
    return _counts(skip: mangaTitleLocked);
  }

  /// How many chapters in the index (saved, on their way or failed) belong
  /// to a title [shownTitles] leaves out.
  int get hiddenChapterCount {
    followMangaAdultLock();
    _rev.value;
    var hidden = 0;
    for (final row in _chapters.values) {
      if (mangaTitleLocked('${row['slug']}')) hidden++;
    }
    return hidden;
  }

  /// The three counts over the index rows, without the rows of a title
  /// [skip] names (by slug).
  ({int saved, int active, int failed}) _counts(
      {bool Function(String slug)? skip}) {
    _rev.value;
    var saved = 0;
    var active = 0;
    var failed = 0;
    for (final row in _chapters.values) {
      if (skip != null && skip('${row['slug']}')) continue;
      switch (row['state']) {
        case 'done':
          saved++;
        case 'queued' || 'downloading':
          active++;
        case 'failed':
          failed++;
      }
    }
    return (saved: saved, active: active, failed: failed);
  }

  /// The title's stored display name, if it has anything in the index.
  String? titleOf(String slug) => _titles[slug]?['title']?.toString();

  List<MangaDlChapter> _ordered(List<MangaDlChapter> list) {
    final byId = {for (final c in list) c.id: c};
    return [
      for (final ch in orderedChapters([for (final c in list) c.toChapter()]))
        byId[ch.id]!,
    ];
  }

  MangaDlChapter _chapterOf(String id, Map<String, dynamic> row) =>
      MangaDlChapter(
        id: id,
        slug: '${row['slug']}',
        title: '${row['title'] ?? ''}',
        number: (row['number'] as num?)?.toDouble(),
        files: [for (final f in (row['files'] as List? ?? const [])) '$f'],
        bytes: (row['bytes'] as num?)?.toInt() ?? 0,
        state: status(id).value,
      );

  /// The title's detail as last seen when a chapter was queued (title, cover,
  /// type and the FULL chapter list), so an offline reader can still find
  /// next / previous chapters. Null when nothing of [slug] was downloaded.
  MangaDetail? offlineDetail(String slug) {
    final t = _titles[slug];
    if (t == null) return null;
    return MangaDetail(
      title: '${t['title'] ?? ''}',
      thumbnail: '${t['thumbnail'] ?? ''}',
      status: '',
      genres: const [],
      type: t['type']?.toString(),
      chapters: [
        for (final c in (t['chapters'] as List? ?? const []))
          if (c is Map)
            MangaChapter('${c['id']}', '${c['title'] ?? ''}',
                number: (c['number'] as num?)?.toDouble()),
      ],
    );
  }

  /// Completes once nothing is queued or downloading (tests, mostly).
  Future<void> get idle {
    if (_current == null && _queue.isEmpty) return Future.value();
    return (_idle ??= Completer<void>()).future;
  }

  // ---- mutations -------------------------------------------------------------

  /// Queue [chapters] of the title [slug] (pass them oldest first; that is
  /// the download order). Chapters already done, queued or downloading are
  /// skipped; failed ones are retried. Returns how many were queued.
  int enqueue(MangaDetail detail, String slug, List<MangaChapter> chapters) {
    _titles[slug] = {
      'slug': slug,
      'title': detail.title,
      'thumbnail': detail.thumbnail,
      if (detail.type != null) 'type': detail.type,
      'chapters': [
        for (final c in detail.chapters)
          {'id': c.id, 'title': c.title, 'number': chapterNumberOf(c)},
      ],
    };
    var n = 0;
    for (final ch in chapters) {
      if (ch.id.isEmpty) continue;
      final s = status(ch.id).value;
      if (s.isDone || s.isActive) continue;
      _chapters[ch.id] = {
        ..._chapters[ch.id] ?? const {},
        'id': ch.id,
        'slug': slug,
        'title': ch.title,
        'number': chapterNumberOf(ch),
        'state': 'queued',
        'error': null,
      };
      _queue.add(ch.id);
      _setStatus(ch.id, MangaDlState.queued);
      n++;
    }
    _save();
    if (n > 0) _pump();
    return n;
  }

  /// Queue a failed chapter again (it resumes from the pages it saved).
  void retry(String chapterId) {
    final row = _chapters[chapterId];
    if (row == null || !status(chapterId).value.isFailed) return;
    row['state'] = 'queued';
    row['error'] = null;
    _queue.add(chapterId);
    _setStatus(chapterId, MangaDlState.queued);
    _save();
    _pump();
  }

  /// Remove [chapterId]: stops it if it is downloading, deletes its files
  /// and its index entry.
  Future<void> delete(String chapterId) async {
    final row = _chapters.remove(chapterId);
    _queue.remove(chapterId);
    if (_current == chapterId) {
      _cancelled.add(chapterId);
      // Frees the queue now: in-flight requests end instead of being waited
      // out.
      _token?.cancel('deleted');
    }
    _setStatus(chapterId, MangaDlState.none);
    if (row != null) {
      final slug = '${row['slug']}';
      if (!_chapters.values.any((r) => r['slug'] == slug)) {
        _titles.remove(slug);
      }
    }
    _save();
    if (row == null) return;
    if (!isReady) await ready;
    final root = _rootPath;
    if (root == null) return;
    try {
      final dir =
          Directory('$root/${mangaDlChapterRelDir('${row['slug']}', chapterId)}');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// [delete] for every chapter of [slug].
  Future<void> deleteTitle(String slug) async {
    final ids = [
      for (final e in _chapters.entries)
        if (e.value['slug'] == slug) e.key,
    ];
    for (final id in ids) {
      await delete(id);
    }
  }

  // ---- engine ----------------------------------------------------------------

  void _pump() {
    if (_current != null) return;
    if (_queue.isEmpty) {
      final c = _idle;
      _idle = null;
      c?.complete();
      return;
    }
    final id = _queue.removeAt(0);
    _current = id;
    final token = _token = CancelToken();
    _download(id, token).whenComplete(() {
      _current = null;
      if (identical(_token, token)) _token = null;
      _cancelled.remove(id);
      _pump();
    });
  }

  bool _gone(String id) => _cancelled.contains(id) || !_chapters.containsKey(id);

  void _fail(String id, String error) {
    if (_gone(id)) return;
    _chapters[id]!['state'] = 'failed';
    _chapters[id]!['error'] = error;
    _setStatus(id, MangaDlState.failed(error));
    _save();
  }

  /// [request], failing after [_requestTimeout] or as soon as [token] is
  /// cancelled.
  Future<T> _bounded<T>(Future<T> request, CancelToken token) =>
      Future.any<T>([
        request,
        token.whenCancel.then<T>((e) => throw e),
      ]).timeout(_requestTimeout);

  Future<void> _download(String id, CancelToken token) async {
    final row = _chapters[id];
    if (row == null) return;
    row['state'] = 'downloading';
    _setStatus(id, MangaDlState.downloading(0));
    _save();

    // The page list, from the server every time (URLs can expire, and a
    // refused chapter must stay refused).
    final List<String> urls;
    try {
      urls = await _bounded(_fetchPages(id), token);
    } on MangaApiException catch (e) {
      return _fail(id,
          e.unavailable ? MangaDlError.unavailable : MangaDlError.network);
    } catch (_) {
      return _fail(id, MangaDlError.network);
    }
    if (_gone(id)) return;
    if (urls.isEmpty) return _fail(id, MangaDlError.unavailable);

    try {
      if (!isReady) await ready;
      final root = _rootPath;
      if (root == null) return _fail(id, MangaDlError.pages);
      final dir = Directory('$root/${mangaDlChapterRelDir('${row['slug']}', id)}');
      await dir.create(recursive: true);

      // Pages already saved (resume). A body that doesn't sniff as an image
      // is deleted and fetched again.
      final saved = <int, File>{};
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        final m = RegExp(r'^(\d{3,})\.([a-z0-9]+)$').firstMatch(name);
        if (m == null) {
          if (name.endsWith('.part')) await e.delete().catchError((_) => e);
          continue;
        }
        final i = int.parse(m.group(1)!);
        if (i < urls.length && imageFileLooksValidSync(e)) {
          saved[i] = e;
        } else {
          await e.delete().catchError((_) => e);
        }
      }

      final missing = [
        for (var i = 0; i < urls.length; i++)
          if (!saved.containsKey(i)) i,
      ];
      var have = saved.length;
      _setStatus(id, MangaDlState.downloading(have / urls.length));

      var cursor = 0;
      var anyFailed = false;
      Future<void> worker() async {
        while (!anyFailed && !_gone(id)) {
          if (cursor >= missing.length) return;
          final i = missing[cursor++];
          final f = await _fetchPage(urls[i], dir.path, i, token);
          if (_gone(id)) return;
          if (f == null) {
            anyFailed = true;
            return;
          }
          saved[i] = f;
          have++;
          _setStatus(id, MangaDlState.downloading(have / urls.length));
        }
      }

      await Future.wait(List.generate(imageConcurrency, (_) => worker()));
      if (_gone(id)) {
        // Deleted mid-download: [delete] may have run before our last write.
        if (!_chapters.containsKey(id)) {
          await dir.delete(recursive: true).catchError((_) => dir);
        }
        return;
      }
      if (anyFailed || saved.length < urls.length) {
        return _fail(id, MangaDlError.pages);
      }
      var bytes = 0;
      final files = <String>[];
      for (var i = 0; i < urls.length; i++) {
        final f = saved[i]!;
        files.add(f.uri.pathSegments.last);
        bytes += await f.length();
      }
      row
        ..['state'] = 'done'
        ..['error'] = null
        ..['files'] = files
        ..['bytes'] = bytes;
      _setStatus(id, MangaDlState.done);
      _save();
    } catch (_) {
      _fail(id, MangaDlError.pages);
    }
  }

  /// One page with the CDN's headers (Referer). Only a body that sniffs as
  /// an image is kept, written via `.part` + rename so a kill mid-write never
  /// leaves a truncated page that counts as saved. Null on failure.
  Future<File?> _fetchPage(
      String url, String dir, int index, CancelToken token) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (token.isCancelled) return null;
      try {
        final res = await _bounded(
          _dio.get<List<int>>(
            url,
            options: Options(
              responseType: ResponseType.bytes,
              headers: ImageHeaders.forUrl(url),
            ),
            cancelToken: token,
          ),
          token,
        );
        final data = res.data;
        if (res.statusCode == 200 && data != null && looksLikeImage(data)) {
          final bytes = data is Uint8List ? data : Uint8List.fromList(data);
          final page =
              File('$dir/${mangaDlPageBase(index)}.${imageExtForBytes(bytes)}');
          final part = File('${page.path}.part');
          await part.writeAsBytes(bytes, flush: true);
          await part.rename(page.path);
          return page;
        }
      } catch (_) {}
    }
    return null;
  }
}

/// [MangaDownloads.hiddenChapterCount] of the registered downloader; none
/// when it isn't running. Reactive inside an `Obx`.
int hiddenMangaChapters() => Get.isRegistered<MangaDownloads>()
    ? Get.find<MangaDownloads>().hiddenChapterCount
    : 0;
