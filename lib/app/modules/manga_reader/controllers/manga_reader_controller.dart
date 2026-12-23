import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:gal/gal.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:share_plus/share_plus.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/manga/reader_extras.dart';
import 'package:suraj_anime/app/data/manga/reader_mode.dart';
import 'package:suraj_anime/app/data/manga/reader_progress.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/volume_keys.dart';

export 'package:suraj_anime/app/data/manga/reader_mode.dart' show ReaderMode;

// ---- page sources -----------------------------------------------------------
//
// A chapter is shown as a list of page SOURCES: an image URL, or (once a
// chapter is downloaded) an absolute file path. [MangaReaderController] turns
// a chapter id into that list in one place ([MangaReaderController.pagesOf])
// and a source into an image in another ([ReaderPageProvider]). A chapter in
// [MangaDownloads] reads its saved files ([MangaDownloads.localPages]) and
// never asks the network for its pages; every other part of the reader stays
// the same.

/// The page sources of one chapter, in reading order.
typedef ChapterPagesLoader = Future<List<String>> Function(String chapterId);

/// The image for one page source (before any decode-size cap).
typedef ReaderPageProvider = ImageProvider Function(String src);

/// A page source that is a file on this device rather than a URL.
bool isLocalPageSource(String src) =>
    !src.startsWith('http://') && !src.startsWith('https://');

/// A saved file when the chapter is downloaded, else the network image with
/// the CDN's required headers (cached on disk under the URL, which is also
/// what [defaultWarmDisk] fills).
ImageProvider defaultReaderPageProvider(String src) => isLocalPageSource(src)
    ? FileImage(File(src))
    : CachedNetworkImageProvider(src, headers: ImageHeaders.forUrl(src));

/// Fills the disk cache for one page without decoding it.
Future<void> defaultWarmDisk(String src) => DefaultCacheManager()
    .getSingleFile(src, headers: ImageHeaders.forUrl(src));

/// The manga reader: one chapter, in vertical-strip or paged (LTR / RTL)
/// mode. Port of mugen_app's `MangaReaderScreen` state.
///
/// Owns the page list, layout preferences, the list/pager controllers,
/// progress saving, next/prev chapter, volume-key paging, brightness and the
/// page actions. The vertical strip-zoom engine is pure gesture/animation
/// state and lives in the view; it reports [pinching] / [pagedZoomed] here.
///
/// Registered per chapter id (tag) by `MangaReaderBinding`: chapter → chapter
/// REPLACES the route, and the new reader's controller is created before the
/// old one closes.
class MangaReaderController extends GetxController {
  MangaReaderController({
    required this.args,
    MangaApi? api,
    MangaLocal? local,
    ChapterPagesLoader? loadPages,
    ReaderPageProvider? pageProvider,
    VolumeKeySource? volumeKeys,
    Future<void> Function(String src)? warmDisk,
    MangaDownloads? downloads,
  })  : _injectedApi = api,
        _injectedDownloads = downloads,
        _injectedLocal = local,
        _injectedLoader = loadPages,
        _pageProvider = pageProvider ?? defaultReaderPageProvider,
        _volumeKeys = volumeKeys ?? VolumeKeys.platform,
        _warmDisk = warmDisk ?? defaultWarmDisk;

  /// The route arguments.
  final MangaReaderContext args;

  final MangaApi? _injectedApi;
  final MangaLocal? _injectedLocal;
  final MangaDownloads? _injectedDownloads;
  final ChapterPagesLoader? _injectedLoader;
  final ReaderPageProvider _pageProvider;
  final VolumeKeySource _volumeKeys;
  final Future<void> Function(String src) _warmDisk;

  MangaApi get _api => _injectedApi ?? Get.find<MangaApi>();
  MangaLocal get _local => _injectedLocal ?? Get.find<MangaLocal>();

  /// Offline chapters; null where the downloader isn't running (tests).
  MangaDownloads? get _downloads =>
      _injectedDownloads ??
      (Get.isRegistered<MangaDownloads>() ? Get.find<MangaDownloads>() : null);

  /// The page sources of [id]: its saved files when it is downloaded (no
  /// network call at all), else the server's page list.
  Future<List<String>> pagesOf(String id) async {
    // Already fetched by the chapter gate before it asked for the ad.
    final handed = ChapterPagesHandoff.take(id);
    if (handed != null) return handed;
    final dl = _downloads;
    if (dl != null) {
      if (!dl.isReady) await dl.ready;
      final local = dl.localPages(id);
      if (local != null) return [for (final f in local) f.path];
    }
    final loader = _injectedLoader ?? _api.chapterPages;
    return loader(id);
  }

  static const modeLabels = {
    ReaderMode.vertical: 'Vertical scroll',
    ReaderMode.pagedLtr: 'Paged — left to right',
    ReaderMode.pagedRtl: 'Paged — right to left',
  };

  String get chapterId => args.chapterId;

  /// From the arguments, else derived from the chapter id, so next/prev work
  /// for a reader opened from a bare link.
  late final String? slug = args.slug ?? slugFromChapterId(args.chapterId);

  ReaderProgressSaver? _saver;

  // ---- list / pager --------------------------------------------------------

  final itemScroll = ItemScrollController();
  final itemPositions = ItemPositionsListener.create();

  /// Vertical mode: scroll by pixels (volume keys) without touching the
  /// strip-zoom anchoring, which goes through [itemScroll].
  final scrollOffset = ScrollOffsetController();

  PageController? _pageController;

  /// The paged reader's controller, created at the current page on first use
  /// (and again after a mode switch). Index [pageCount] is the end card.
  PageController pagedController() => _pageController ??= PageController(
        initialPage: (resumeApplied ? page : (_resumeIndex ?? 0))
            .clamp(0, pageCount)
            .toInt(),
      );

  /// The view resets its strip zoom here when the mode changes.
  VoidCallback? onResetZoom;

  /// Set by the view: two fingers on the vertical strip / the current paged
  /// page is zoomed (swipes pan it instead of turning the page).
  bool pinching = false;
  bool pagedZoomed = false;

  /// Set by the view: the reader's height, for volume-key scrolling.
  double viewportHeight = 0;

  /// Set by the view: decode width cap in physical pixels (null = none).
  int? decodeWidth;

  /// Set by the view: the root messenger, which outlives this route.
  ScaffoldMessengerState? messenger;

  // ---- state ---------------------------------------------------------------

  /// The page sources; null while loading or after a failure.
  List<String>? pages;
  bool loading = true;
  bool failed = false;

  MangaDetail? detail;
  MangaChapter? next;
  MangaChapter? prev;

  ReaderMode mode = ReaderMode.pagedLtr;
  bool fitWidth = false;
  bool autoAdvanceOn = true;
  bool volumeKeysOn = false;

  /// Top/bottom chrome visible.
  bool overlay = true;
  bool sliderDragging = false;

  /// 0-based page on screen, and the chapter's page count (0 until loaded).
  int page = 0;
  int pageCount = 0;
  bool userScrolled = false;
  bool resumeApplied = false;

  /// 0-based page to open at; from the arguments, else the local hint.
  int? _resumeIndex;
  int? get resumeIndex => _resumeIndex;

  double brightness = 0.6;
  bool _brightnessKnown = false;

  /// The brightness plugin failed (or isn't present): dim with an overlay.
  bool useDimOverlay = false;

  bool _autoAdvanced = false;
  bool loadingNext = false;
  bool _preloadedNext = false;

  bool _volumeClaimed = false;
  bool _routeCurrent = true;
  StreamSubscription<String>? _volumeSub;

  /// The running next-chapter disk prefetch; cancelled when leaving.
  BoundedPrefetcher<String>? _nextPrefetch;

  /// This title's detail controller, when its page is under the reader.
  MangaDetailController? get _detailController {
    final s = slug;
    if (s == null || !Get.isRegistered<MangaDetailController>(tag: s)) {
      return null;
    }
    return Get.find<MangaDetailController>(tag: s);
  }

  String get displayTitle {
    final d = detail;
    return args.displayTitle == 'Reader' && d != null && d.title.isNotEmpty
        ? d.title
        : args.displayTitle;
  }

  MangaChapter? get currentChapter =>
      detail?.chapters.where((c) => c.id == chapterId).firstOrNull;

  String get chapterTitle => args.chapterTitle.isNotEmpty
      ? args.chapterTitle
      : (currentChapter?.title ?? '');

  List<MangaChapter> get chapters => detail?.chapters ?? const [];

  /// Finished chapters, for the chapter picker's ticks.
  MangaReads? get reads => _detailController?.reads.value;

  // ---- lifecycle -----------------------------------------------------------

  @override
  void onInit() {
    super.onInit();
    final p = args.pageIndex;
    if (p != null && p > 0) _resumeIndex = p;
    final s = slug;
    if (s != null) {
      _local.setLastChapter(s, chapterId).catchError((_) {});
      _saver = ReaderProgressSaver(
        slug: s,
        chapterId: chapterId,
        chapterNumber: chapterNumberFromTitle(args.chapterTitle),
        title: args.displayTitle == 'Reader' ? null : args.displayTitle,
        thumbnail: args.thumbnail,
        local: _local,
        send: _api.saveProgress,
        onResult: _onProgressResult,
      );
    }
    itemPositions.itemPositions.addListener(_onPositions);
    // Reading is passive, like watching: don't let the screen dim or lock.
    ReaderWakelock.acquire();
    ReaderScreen.opened();
    _loadPrefs();
    _enterImmersive();
    final savedBrightness = _savedBrightness();
    if (savedBrightness != null) {
      // Same path as the slider, minus the save: screen or overlay matches.
      _applyBrightness(savedBrightness);
    } else {
      _readBrightness();
    }
    loadPages();
    _loadDetail();
  }

  @override
  void onClose() {
    ReaderWakelock.release();
    _applyVolumeKeys(false);
    _nextPrefetch?.cancel();
    itemPositions.itemPositions.removeListener(_onPositions);
    final detailController = _detailController;
    _saver?.dispose().then((_) {
      // The detail page under the reader refreshes its Continue button.
      if (detailController != null && !detailController.isClosed) {
        detailController.refreshResume();
      }
    });
    _pageController?.dispose();
    // Only the last reader restores the screen: on next chapter the new
    // reader has already opened (immersive, its brightness) by now.
    final lastReader = ReaderScreen.closed();
    if (lastReader) {
      try {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } catch (_) {}
      if (!useDimOverlay && _brightnessKnown) {
        try {
          ScreenBrightness().resetApplicationScreenBrightness().catchError(
                (_) {},
              );
        } catch (_) {}
      }
    }
    _evictPages(keepResumeWindow: lastReader);
    super.onClose();
  }

  // ---- setup ---------------------------------------------------------------

  void _loadPrefs() {
    try {
      final s = slug;
      final perTitle =
          s == null ? null : readerModeFromName(_local.readerMode(s));
      final initial = resolveReaderMode(
        perTitle: perTitle,
        global: readerModeFromName(_local.globalReaderMode),
        fallback: mode,
      );
      if (initial != mode) _switchMode(initial);
      fitWidth = _local.fitWidth;
      autoAdvanceOn = _local.autoAdvance;
      volumeKeysOn = _local.volumeKeys;
      if (_resumeIndex == null && s != null) {
        final pos = _local.localPosition(s);
        // Resume mid-chapter only; a finished chapter reopens at the start.
        if (pos != null &&
            pos.chapterId == chapterId &&
            pos.page > 0 &&
            (pos.totalPages == 0 || pos.page < pos.totalPages - 1)) {
          _resumeIndex = pos.page;
        }
      }
    } catch (_) {}
    _syncVolumeKeys();
  }

  /// The chapter's page sources. Also the retry.
  Future<void> loadPages() async {
    loading = true;
    failed = false;
    update();
    try {
      final list = await pagesOf(chapterId);
      if (isClosed) return;
      pages = list;
      pageCount = list.length;
      if (!resumeApplied) _applyResumeIfReady();
    } catch (_) {
      if (isClosed) return;
      failed = true;
    }
    loading = false;
    update();
  }

  /// The detail (chapters → next/prev, title, cover): borrowed from
  /// the detail page when it is under the reader, else fetched. A title with
  /// downloads first takes the copy stored with them, so offline the reader
  /// still knows its next / previous chapter; the server's copy replaces it
  /// when it arrives.
  Future<void> _loadDetail() async {
    final s = slug;
    if (s == null) return;
    MangaDetail? d = _detailController?.detail.value;
    if (d == null) {
      final offline = _downloads?.offlineDetail(s);
      if (offline != null) _applyDetail(offline);
      try {
        d = await _api.detail(s);
      } catch (_) {
        return;
      }
    }
    if (isClosed) return;
    _applyDetail(d);
  }

  void _applyDetail(MangaDetail d) {
    detail = d;
    next = nextChapter(d.chapters, chapterId);
    prev = prevChapter(d.chapters, chapterId);
    final saver = _saver;
    if (saver != null) {
      saver.title ??= d.title.isEmpty ? null : d.title;
      saver.thumbnail ??= d.thumbnail.isEmpty ? null : d.thumbnail;
      final cur = currentChapter;
      if (cur != null) saver.chapterNumber ??= chapterNumberOf(cur);
    }
    // Already deep into a short chapter when the detail arrived.
    if (pageCount > 0 && shouldPrefetchNext(page, pageCount)) _preloadNext();
    update();
  }

  void _enterImmersive() {
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {}
  }

  Future<void> _readBrightness() async {
    try {
      final v = await ScreenBrightness().application;
      if (isClosed) return;
      brightness = v.clamp(0.05, 1.0).toDouble();
      _brightnessKnown = true;
    } catch (_) {
      if (isClosed) return;
      useDimOverlay = true;
    }
    update();
  }

  double? _savedBrightness() {
    try {
      return _local.readerBrightness?.clamp(0.05, 1.0).toDouble();
    } catch (_) {
      return null;
    }
  }

  Future<void> setBrightness(double v) {
    try {
      _local.readerBrightness = v;
    } catch (_) {}
    return _applyBrightness(v);
  }

  Future<void> _applyBrightness(double v) async {
    brightness = v;
    update();
    if (useDimOverlay) return;
    try {
      await ScreenBrightness().setApplicationScreenBrightness(v);
      _brightnessKnown = true;
    } catch (_) {
      if (isClosed) return;
      useDimOverlay = true;
      update();
    }
  }

  // ---- progress ------------------------------------------------------------

  void _onProgressResult(MangaProgressResult r) {
    // Kiro awards no XP, so this is null in practice; shown if it ever isn't.
    final toast = r.toast;
    if (toast != null) _toast(toast);
  }

  /// A page (0-based) became the one on screen.
  void onPageVisible(int index) {
    if (pageCount <= 0) return;
    final i = index.clamp(0, pageCount - 1);
    if (i > 0) userScrolled = true;
    if (i != page) {
      page = i;
      // Reading hides the chrome; the slider drives pages itself.
      if (overlay && !sliderDragging && resumeApplied) overlay = false;
      update();
    }
    _saver?.update(i + 1, pageCount);
    if (shouldPrefetchNext(i, pageCount)) _preloadNext();
  }

  void _onPositions() {
    if (mode != ReaderMode.vertical || pageCount <= 0) return;
    final positions = itemPositions.itemPositions.value;
    if (positions.isEmpty) return;
    final items = [
      for (final p in positions)
        (
          index: p.index,
          leading: p.itemLeadingEdge,
          trailing: p.itemTrailingEdge,
        ),
    ];
    if (items.any((e) => e.index == 0 && e.leading < -0.02)) {
      userScrolled = true;
    }
    final idx = visiblePageIndex(items, pageCount);
    if (idx != null && userScrolled) onPageVisible(idx);

    // Auto-advance once the end card is well into view.
    final footer = items.where((e) => e.index >= pageCount).firstOrNull;
    final n = next;
    if (footer != null && footer.leading < 0.6 && userScrolled) {
      _saver?.markComplete();
      if (autoAdvanceOn && !_autoAdvanced && n != null) {
        _autoAdvanced = true;
        loadingNext = true;
        update();
        // Brief beat so the overlay is perceivable before the route swaps.
        Future.delayed(const Duration(milliseconds: 600), () async {
          if (isClosed) return;
          // An auto-advance never raises the unlock dialog: a free reader
          // outside the ad-free window stays on the end card and taps Next.
          await openChapter(n, automatic: true);
          if (isClosed) return;
          loadingNext = false;
          update();
        });
      }
    }
  }

  /// Paged mode: the pager settled on item [i] ([pageCount] = end card).
  void onPagedPageChanged(int i) {
    if (pagedZoomed) pagedZoomed = false;
    userScrolled = true;
    _precacheAround(i);
    if (i >= pageCount) {
      _saver?.markComplete();
      onPageVisible(pageCount - 1);
    } else {
      onPageVisible(i);
    }
    update();
  }

  void _applyResumeIfReady() {
    final r = _resumeIndex;
    if (pageCount <= 0) return;
    if (r == null || r <= 0) {
      resumeApplied = true;
      return;
    }
    final target = r.clamp(0, pageCount - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed) return;
      if (mode == ReaderMode.vertical) {
        if (itemScroll.isAttached) itemScroll.jumpTo(index: target);
      } else if (_pageController?.hasClients ?? false) {
        _pageController!.jumpToPage(target);
      }
      page = target;
      userScrolled = true;
      resumeApplied = true;
      update();
      _saver?.update(target + 1, pageCount);
    });
  }

  // ---- images ---------------------------------------------------------------

  /// The image for page source [src], capped at [decodeWidth].
  ImageProvider imageFor(String src) =>
      ResizeImage.resizeIfNeeded(decodeWidth, null, _pageProvider(src));

  /// Decode [provider] into the memory cache without a widget.
  void _warmMemory(ImageProvider provider) {
    try {
      final stream = provider.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (_, __) => stream.removeListener(listener),
        onError: (_, __) => stream.removeListener(listener),
      );
      stream.addListener(listener);
    } catch (_) {}
  }

  /// Drops this chapter's decoded pages from Flutter's image cache (never
  /// the files on disk): each is several MB, and they would stay until other
  /// images pushed them out. Leaving the reader keeps the pages around the
  /// one being read ([keepResumeWindow], the window [_precacheAround] warms),
  /// so reopening the chapter paints its page at once; a swap to another
  /// chapter keeps none. Pages decoded under another [decodeWidth] (before a
  /// rotation) have other keys and are left to the cache.
  void _evictPages({required bool keepResumeWindow}) {
    final srcs = pages;
    if (srcs == null) return;
    for (var i = 0; i < srcs.length; i++) {
      if (keepResumeWindow && (i - page).abs() <= 2) continue;
      try {
        // Async, and it needs the painting binding: a failure is nothing
        // to report, the cache just keeps the page a while longer.
        unawaited(imageFor(srcs[i]).evict().catchError((_) => false));
      } catch (_) {}
    }
  }

  void _precacheAround(int at) {
    final imgs = pages;
    if (imgs == null) return;
    for (var i = at - 2; i <= at + 2; i++) {
      if (i < 0 || i >= imgs.length || i == at) continue;
      _warmMemory(imageFor(imgs[i]));
    }
  }

  void _preloadNext() {
    final n = next;
    if (_preloadedNext || n == null) return;
    _preloadedNext = true;
    _prefetchChapter(n.id);
  }

  /// Past ~70% of this chapter: fetch the next one's page list, decode its
  /// first pages into memory (instant open) and warm the DISK cache for all
  /// the rest, 3 at a time. Decoding every page would flood the image cache
  /// and evict the pages being read right now; disk-cached, each later page
  /// still opens without touching the network.
  ///
  /// mugen_app skipped this on a metered connection when its "Wi‑Fi only
  /// downloads" setting was on; Kiro has no such setting, so it always runs
  /// (see [fullChapterPrefetchAllowed] for when one exists).
  Future<void> _prefetchChapter(String nextChapterId) async {
    try {
      // A downloaded next chapter lists its files: nothing to fetch, and
      // only its first pages are decoded (from disk).
      final imgs = await pagesOf(nextChapterId);
      if (isClosed) return;
      for (final src in imgs.take(3)) {
        _warmMemory(imageFor(src));
      }
      final rest = [
        for (final src in imgs.skip(3))
          if (!isLocalPageSource(src)) src,
      ];
      if (rest.isEmpty) return;
      final job = _nextPrefetch = BoundedPrefetcher<String>(
        concurrency: 3,
        // Same key (the URL) and headers the page image uses.
        task: _warmDisk,
      );
      await job.run(rest);
    } catch (_) {
      // A network blip — the next reader loads its pages itself.
    }
  }

  // ---- navigation ----------------------------------------------------------

  /// Next / previous / the chapter sheet / the end card, and the
  /// auto-advance ([automatic]). Goes through the chapter gate like every
  /// other open; the chapter being read is never interrupted -- a window that
  /// lapsed mid-chapter is asked about here, at the next one. Completes at
  /// once when the chapter was not opened.
  Future<void> openChapter(MangaChapter ch, {bool automatic = false}) async {
    await openMangaReader(
      chapterId: ch.id,
      title: displayTitle,
      chapterTitle: ch.title,
      slug: slug,
      thumbnail: args.thumbnail ??
          ((detail?.thumbnail.isEmpty ?? true) ? null : detail!.thumbnail),
      replace: true,
      automatic: automatic,
      // Not awaited, as before: the save must not hold the page turn.
      beforeOpen: () {
        _saver?.flush();
      },
      stillWanted: () => !isClosed,
    );
  }

  void goToPage(int i) {
    if (pageCount <= 0) return;
    final target = i.clamp(0, pageCount - 1);
    if (mode == ReaderMode.vertical) {
      if (itemScroll.isAttached) itemScroll.jumpTo(index: target);
    } else {
      _pageController?.jumpToPage(target);
    }
    userScrolled = true;
    onPageVisible(target);
  }

  void _switchMode(ReaderMode m) {
    mode = m;
    pinching = false;
    pagedZoomed = false;
    onResetZoom?.call();
    // Recreated at the current page by the next build.
    _pageController?.dispose();
    _pageController = null;
  }

  /// The viewer picked [m]: remembered for this title (wins next time) and
  /// globally (what titles without their own choice open in).
  void setMode(ReaderMode m) {
    if (m == mode) return;
    _switchMode(m);
    update();
    try {
      final s = slug;
      if (s != null) _local.setReaderMode(s, m.name).catchError((_) {});
      _local.globalReaderMode = m.name;
    } catch (_) {}
  }

  void setFitWidth(bool v) {
    fitWidth = v;
    _local.fitWidth = v;
    update();
  }

  void setAutoAdvance(bool v) {
    autoAdvanceOn = v;
    _local.autoAdvance = v;
    update();
  }

  void setVolumeKeys(bool v) {
    volumeKeysOn = v;
    _local.volumeKeys = v;
    update();
    _syncVolumeKeys();
  }

  void toggleOverlay() {
    overlay = !overlay;
    update();
  }

  /// A tap at [fraction] of the reader's width.
  void onTap(double fraction) {
    // A zoomed page is being explored: taps only toggle the chrome, never
    // turn the page out from under the reader.
    if (mode == ReaderMode.vertical || pageCount <= 0 || pagedZoomed) {
      toggleOverlay();
      return;
    }
    // Paged: outer edges turn the page, the middle toggles the chrome.
    final delta = tapTurnDelta(fraction, rtl: mode == ReaderMode.pagedRtl);
    if (delta != null) {
      turn(delta);
    } else {
      toggleOverlay();
    }
  }

  /// Paged mode: animate [delta] pages in reading order.
  void turn(int delta) {
    final c = _pageController;
    if (c == null || !c.hasClients) return;
    final cur = c.page?.round() ?? page;
    final target =
        pagedTurnTarget(current: cur, pageCount: pageCount, delta: delta);
    if (target == null) return;
    c.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  // ---- volume keys -----------------------------------------------------------

  /// The view reports whether the reader is the top route: with a sheet or
  /// another screen over it the keys control the volume again.
  void setRouteCurrent(bool current) {
    _routeCurrent = current;
    _syncVolumeKeys();
  }

  void _syncVolumeKeys() => _applyVolumeKeys(volumeKeysOn && _routeCurrent);

  /// Claim/release native volume-key interception to match [on]. Listening
  /// first: MainActivity only swallows the keys while Dart is listening.
  void _applyVolumeKeys(bool on) {
    if (on && !_volumeClaimed && _volumeKeys.supported && !isClosed) {
      _volumeClaimed = true;
      _volumeSub = _volumeKeys.presses.listen(_onVolumeKey);
      _volumeKeys.claim();
    } else if (!on && _volumeClaimed) {
      _volumeClaimed = false;
      _volumeSub?.cancel();
      _volumeSub = null;
      _volumeKeys.release();
    }
  }

  bool get volumeKeysSupported => _volumeKeys.supported;

  void _onVolumeKey(String raw) {
    final key = parseVolumeKey(raw);
    if (key == null || isClosed || pageCount <= 0 || !_routeCurrent) return;
    if (mode == ReaderMode.vertical) {
      if (pinching) return;
      final dy = verticalKeyScroll(key, viewportHeight);
      if (dy == 0) return;
      userScrolled = true;
      try {
        scrollOffset
            .animateScroll(
              offset: dy,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            )
            .catchError((_) {});
      } catch (_) {}
    } else {
      turn(volumeTurnDelta(key));
    }
  }

  // ---- page actions ----------------------------------------------------------

  void _toast(String msg) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(msg, textAlign: TextAlign.center),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  void copyPageLink(String src) {
    Clipboard.setData(ClipboardData(text: src));
    _toast('Page link copied');
  }

  /// The page's bytes: the downloaded file, else the image cache's copy (the
  /// same URL key the reader filled; fetched with the CDN headers if it was
  /// evicted).
  Future<Uint8List> _pageBytes(String src) async {
    if (isLocalPageSource(src)) return File(src).readAsBytes();
    final f = await DefaultCacheManager().getSingleFile(
      src,
      headers: ImageHeaders.forUrl(src),
    );
    return f.readAsBytes();
  }

  /// The page written to a temp file whose extension matches its real format
  /// (the gallery writer and share targets both go by the extension).
  Future<({String path, String mime})> _pageTempFile(
      String src, int index) async {
    final bytes = await _pageBytes(src);
    final ext = imageExtForBytes(bytes);
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/kiro_page_${index + 1}_$stamp.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return (path: file.path, mime: imageMimeForExt(ext));
  }

  Future<void> savePage(String src, int index) async {
    try {
      if (!await Gal.hasPermission(toAlbum: true) &&
          !await Gal.requestPermission(toAlbum: true)) {
        _toast('Allow photo access to save pages');
        return;
      }
      final f = await _pageTempFile(src, index);
      await Gal.putImage(f.path, album: kAppName);
      _toast('Saved to gallery');
    } catch (_) {
      _toast('Couldn’t save this page');
    }
  }

  Future<void> sharePage(String src, int index) async {
    try {
      final f = await _pageTempFile(src, index);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(f.path, mimeType: f.mime)]),
      );
    } catch (_) {
      _toast('Couldn’t share this page');
    }
  }
}
