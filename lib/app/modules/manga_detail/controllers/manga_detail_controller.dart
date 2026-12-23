import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_recommend.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// The slug a `MANGA_DETAIL` route was opened with: the bare String, or a
/// map carrying `slug` (tolerated for pushes / deep links). Empty otherwise.
String mangaDetailSlugFrom(Object? args) {
  if (args is String) return args.trim();
  if (args is Map) return (args['slug'] ?? '').toString().trim();
  return '';
}

/// The key of "open the comment thread" in a `MANGA_DETAIL` route's
/// arguments, beside `slug`: set by a tapped reply notification.
const String kMangaOpenCommentsArg = 'openComments';

/// Whether a `MANGA_DETAIL` route's arguments ask for the comment thread.
bool mangaDetailOpensComments(Object? args) =>
    args is Map && args[kMangaOpenCommentsArg] == true;

/// Where "Continue" should take the reader: a chapter plus the 0-based page
/// to resume at (0 = from the top). The server's position wins over this
/// device's; the device's last-opened chapter is the last resort.
({MangaChapter chapter, int pageIndex})? resolveResume({
  required List<MangaChapter> chapters,
  MangaReads? reads,
  MangaReadPosition? localPosition,
  String? localLastChapterId,
}) {
  final pos = reads?.last ?? localPosition;
  final id = pos?.chapterId ?? localLastChapterId;
  if (id == null) return null;
  final ch = chapters.where((c) => c.id == id).firstOrNull;
  if (ch == null) return null;
  final page = pos != null && pos.chapterId == id ? pos.page : 0;
  // A finished chapter resumes at the next one, from the top.
  final finished = pos != null &&
      pos.chapterId == id &&
      pos.totalPages > 0 &&
      page >= pos.totalPages - 1;
  if (finished) {
    final next = nextChapter(chapters, id);
    if (next != null) return (chapter: next, pageIndex: 0);
  }
  return (chapter: ch, pageIndex: finished ? 0 : page);
}

/// One manga title: detail, resume point, the viewer's readlist entry
/// (status / score / new-chapter alerts) and the "You may also like" rail.
///
/// Registered per slug (tag = slug) by `MangaDetailBinding`, so a detail
/// opened from another detail's rail gets its own controller.
///
/// [MangaApi] does not touch [MangaLocal]; this controller mirrors the
/// signed-in readlist into [MangaLocal.readlistCache] (painted first, then
/// refreshed) and records the last-opened chapter.
class MangaDetailController extends GetxController {
  MangaDetailController({
    required this.routeSlug,
    MangaApi? api,
    MangaLocal? local,
    bool Function()? signedIn,
    Future<void> Function(String topic, bool subscribe)? setTopic,
    Future<List<MangaCard>> Function(List<String> genres)? genreRecs,
    MangaDownloads? downloads,
  })  : _injectedApi = api,
        _injectedDownloads = downloads,
        _injectedLocal = local,
        _signedIn = signedIn ?? _firebaseSignedIn,
        _setTopic = setTopic ?? fcmSetTopic,
        _injectedGenreRecs = genreRecs;

  /// The slug the route was opened with.
  final String routeSlug;

  final MangaApi? _injectedApi;
  final MangaLocal? _injectedLocal;
  final MangaDownloads? _injectedDownloads;
  final bool Function() _signedIn;
  final Future<void> Function(String topic, bool subscribe) _setTopic;
  final Future<List<MangaCard>> Function(List<String> genres)?
      _injectedGenreRecs;

  MangaApi get _api => _injectedApi ?? Get.find<MangaApi>();
  MangaLocal get _local => _injectedLocal ?? Get.find<MangaLocal>();

  /// Offline chapters; null where the downloader isn't running (the chapter
  /// list then shows no download controls).
  MangaDownloads? get downloads =>
      _injectedDownloads ??
      (Get.isRegistered<MangaDownloads>() ? Get.find<MangaDownloads>() : null);

  static bool _firebaseSignedIn() => FirebaseAuth.instance.currentUser != null;

  /// Subscribes to or leaves an FCM topic; nothing without the service.
  static Future<void> fcmSetTopic(String topic, bool subscribe) async {
    if (!Get.isRegistered<NotificationService>()) return;
    final fcm = Get.find<NotificationService>();
    await (subscribe
        ? fcm.subscribeToTopic(topic)
        : fcm.unsubscribeFromTopic(topic));
  }

  // ---- state ---------------------------------------------------------------

  final detail = Rxn<MangaDetail>();
  final loading = true.obs;

  /// The load failed for a reason worth retrying (network, 5xx).
  final failed = false.obs;

  /// The server will not serve this title (adult, or unknown upstream).
  final unavailable = false.obs;

  final reads = Rxn<MangaReads>();
  final localLastChapter = RxnString();
  final localPosition = Rxn<MangaReadPosition>();

  /// The viewer's readlist; null while unknown or signed out.
  final readlist = Rxn<List<ReadlistEntry>>();

  /// Optimistic score / notify overrides while a save is in flight (or after
  /// one landed, until the readlist refresh carries it). `scoreOverridden`
  /// distinguishes "override to no score" from "no override".
  final scoreOverride = RxnInt();
  final scoreOverridden = false.obs;
  final notifyOverride = RxnBool();
  final readlistBusy = false.obs;

  /// Raw genre-search results for the rail; null until loaded.
  final alsoLikeRaw = Rxn<List<MangaCard>>();
  final alsoLikeFailed = false.obs;

  // ---- derived -------------------------------------------------------------

  /// The id everything is stored / posted under: the server's canonical slug
  /// when it sent one, else the route slug.
  String get slug => detail.value?.canonicalSlug ?? routeSlug;

  // ---- a thread asked for by a notification ---------------------------------

  /// Whether a reply notification opened this page to show its comments,
  /// and that has not been decided yet.
  bool _commentsAsked = false;

  /// The comment thread may open now. The page shows it and clears this.
  final commentsToOpen = false.obs;

  /// The page was opened from a reply notification: its thread opens once
  /// the title has loaded and is not closed to this viewer. An 18+ title
  /// with 18+ mode off stays on its page, where the Comments button offers
  /// the unlock. A title that did not load opens nothing yet: the thread
  /// stays asked for, and the page's Retry ([load]) is what decides it.
  void openCommentsWhenAllowed() {
    _commentsAsked = true;
    if (!loading.value) _releaseComments();
  }

  void _releaseComments() {
    if (!_commentsAsked) return;
    // The load failed and can be tried again: nothing is known about the
    // title yet, so the thread is neither opened on a guess nor forgotten.
    // A title the server will not serve has no Retry, and its thread goes.
    if (detail.value == null && failed.value) return;
    _commentsAsked = false;
    if (detail.value == null || MangaAdultGate.instance.blocks(slug)) return;
    commentsToOpen.value = true;
  }

  ReadlistEntry? get readlistEntry {
    final list = readlist.value;
    if (list == null) return null;
    for (final e in list) {
      if (e.mangaId == slug) return e;
    }
    return null;
  }

  int? get score =>
      scoreOverridden.value ? scoreOverride.value : readlistEntry?.score;

  bool get notify => notifyOverride.value ?? readlistEntry?.notify ?? true;

  ({MangaChapter chapter, int pageIndex})? get resume {
    final d = detail.value;
    if (d == null) return null;
    return resolveResume(
      chapters: d.chapters,
      reads: reads.value,
      localPosition: localPosition.value,
      localLastChapterId: localLastChapter.value,
    );
  }

  /// "You may also like": the rail's picks minus this title; empty below
  /// [mangaRecMinCards].
  List<MangaCard> get alsoLike {
    final raw = alsoLikeRaw.value;
    if (raw == null) return const [];
    final items = excludeAndDedupe(raw, {
      routeSlug,
      if (detail.value?.canonicalSlug != null) detail.value!.canonicalSlug!,
    });
    return items.length < mangaRecMinCards ? const [] : items;
  }

  // ---- loading -------------------------------------------------------------

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading.value = true;
    failed.value = false;
    unavailable.value = false;
    try {
      detail.value = await _api.detail(routeSlug);
    } on MangaApiException catch (e) {
      if (e.unavailable) {
        unavailable.value = true;
      } else {
        failed.value = true;
      }
    } catch (_) {
      failed.value = true;
    } finally {
      if (!isClosed) loading.value = false;
    }
    if (isClosed) return;
    if (detail.value == null) return _releaseComments();
    // Remembered per slug, so history, downloads and the reader's next
    // chapter stay closed too while 18+ mode is off.
    final adult = detail.value!.isAdult;
    MangaAdultGate.instance.mark(routeSlug, adult: adult);
    MangaAdultGate.instance.mark(slug, adult: adult);
    // Only now is it known whether the thread may open.
    _releaseComments();
    _loadLocalHints();
    unawaited(refreshReads());
    unawaited(refreshReadlist());
    unawaited(loadAlsoLike());
  }

  void _loadLocalHints() {
    localLastChapter.value = _local.lastChapter(slug);
    localPosition.value = _local.localPosition(slug);
  }

  /// The Continue button's inputs again (the reader calls this once its last
  /// progress save lands — chapter → chapter replaces the reader route, so
  /// [read]'s own refresh runs before the viewer is done reading).
  Future<void> refreshResume() {
    _loadLocalHints();
    return refreshReads();
  }

  Future<void> refreshReads() async {
    try {
      final r = await _api.reads(slug);
      if (!isClosed && r != null) reads.value = r;
    } catch (_) {}
  }

  /// Paints the readlist from this device's mirror, then refreshes it from
  /// the server and mirrors the answer. Signed out there is no readlist.
  Future<void> refreshReadlist() async {
    if (!_signedIn()) {
      readlist.value = null;
      return;
    }
    readlist.value ??= _local.readlistCache;
    try {
      final list = await _api.readlist();
      if (isClosed || list == null) return;
      readlist.value = list;
      _local.readlistCache = list;
      // The server's answer now carries whatever was saved.
      scoreOverridden.value = false;
      notifyOverride.value = null;
    } catch (_) {}
  }

  /// The rail's genre search, from the manga home's session cache when that
  /// controller is alive (so the two pages share one cache), else fetched.
  Future<void> loadAlsoLike() async {
    final d = detail.value;
    if (d == null) return;
    final genres = pickSeedGenres(d.genres);
    if (genres.isEmpty) return;
    alsoLikeFailed.value = false;
    try {
      final raw = await _genreRecs(genres);
      if (!isClosed) alsoLikeRaw.value = raw;
    } catch (_) {
      if (!isClosed) alsoLikeFailed.value = true;
    }
  }

  Future<List<MangaCard>> _genreRecs(List<String> genres) async {
    final injected = _injectedGenreRecs;
    if (injected != null) return injected(genres);
    // Registered but not yet built (a lazyPut) would start the whole home
    // load just to answer this; only borrow a live one.
    if (Get.isRegistered<MangaHomeController>() &&
        !Get.isPrepared<MangaHomeController>()) {
      return Get.find<MangaHomeController>().genreRecs(genres);
    }
    final page = await _api.searchPage(MangaSearchQuery(genres: genres));
    return page.items;
  }

  // ---- reading -------------------------------------------------------------

  /// Opens the reader on [ch] (through the chapter gate: a free reader outside
  /// the ad-free window is asked for a short video first) and, once it is
  /// actually opening, records it as this title's last-opened chapter -- a
  /// chapter turned down at the gate leaves Continue where it was. The resume
  /// point is refreshed when the reader closes.
  Future<void> read(MangaChapter ch, {int pageIndex = 0}) async {
    final d = detail.value;
    if (d == null) return;
    final key = slug;
    await openMangaReader(
      chapterId: ch.id,
      title: d.title,
      chapterTitle: ch.title,
      slug: key,
      pageIndex: pageIndex,
      thumbnail: d.thumbnail,
      beforeOpen: () async {
        await _local.setLastChapter(key, ch.id);
        localLastChapter.value = ch.id;
      },
      stillWanted: () => !isClosed,
    );
    if (isClosed) return;
    _loadLocalHints();
    await refreshReads();
  }

  // ---- downloads -----------------------------------------------------------

  /// Queue [chapters] (any order; they download oldest first) for offline
  /// reading. Returns how many were queued, or null when the download was
  /// turned down at the ad gate.
  ///
  /// The anime download's model: starting a download costs one short video
  /// for every free reader, inside the 45-minute window too (only VIP / ads
  /// off on the server skip it). A failed chapter
  /// tapped again resumes without asking (its video was watched when it was
  /// first started). Reading a downloaded chapter is then free.
  Future<int?> download(List<MangaChapter> chapters) async {
    final d = detail.value;
    final dl = downloads;
    if (d == null || dl == null || chapters.isEmpty) return 0;
    // An adult title with 18+ mode off: the 18+ question first; No stops.
    if (!await MangaAdultGate.instance.allow(slug)) return null;
    if (isClosed) return null;
    final wanted = {for (final c in chapters) c.id};
    final ordered = [
      for (final c in orderedChapters(d.chapters))
        if (wanted.contains(c.id) && !dl.status(c.id).value.isDone) c,
    ];
    if (ordered.isEmpty) return 0;
    final fresh = [
      for (final c in ordered)
        if (dl.status(c.id).value.isNone) c
    ];
    if (fresh.isNotEmpty) {
      final gate = MangaChapterGate.resolve();
      if (gate != null) {
        // One gate at a time: a second tap while the dialog or the video is
        // up would ask for a second video.
        if (_downloadGateInFlight) return null;
        _downloadGateInFlight = true;
        try {
          final allowed = await gate.allowDownload(ChapterUnlockTicket(
            chapterId: fresh.first.id,
            title: d.title,
            chapterTitle: fresh.first.title,
            thumbnail: d.thumbnail.isEmpty ? null : d.thumbnail,
            labelOverride:
                fresh.length == 1 ? null : '${fresh.length} chapters',
          ));
          if (!allowed) return null;
        } finally {
          _downloadGateInFlight = false;
        }
        if (isClosed) return null;
      }
    }
    return dl.enqueue(d, slug, ordered);
  }

  bool _downloadGateInFlight = false;

  /// "Download all" is VIP only (owner's rule, 2026-12-16): locked for a
  /// free reader, inside the 45-minute window too. The menu shows a lock.
  bool get downloadAllLocked =>
      MangaChapterGate.resolve()?.downloadAllLocked ?? false;

  /// Every chapter not yet downloaded; with [unreadOnly], only those the
  /// server doesn't have as read. VIP only: a free reader is told so and
  /// offered the VIP page, with no ad and nothing queued (null) -- unless
  /// they buy VIP there, when the batch goes ahead. Null when turned down.
  Future<int?> downloadAll({bool unreadOnly = false}) async {
    final d = detail.value;
    if (d == null) return 0;
    final gate = MangaChapterGate.resolve();
    if (gate != null && gate.downloadAllLocked) {
      await gate.vipOnlyDownloadAll();
      if (isClosed || gate.downloadAllLocked) return null;
    }
    final read = reads.value?.chapterIds ?? const <String>{};
    return download([
      for (final c in d.chapters)
        if (!unreadOnly || !read.contains(c.id)) c,
    ]);
  }

  // ---- readlist ------------------------------------------------------------

  /// Signed out, readlist actions (and posting comments) send the viewer to
  /// sign in. True when they may go ahead.
  bool requireSignIn() {
    if (_signedIn()) return true;
    Get.toNamed(Routes.LOGIN);
    return false;
  }

  /// Sets ([status]) or clears (null) the readlist status. New-chapter alerts
  /// follow the entry: on with a fresh entry (the server's default), off
  /// when it's removed.
  Future<bool> setReadStatus(String? status) async {
    if (!requireSignIn()) return false;
    final d = detail.value;
    final key = slug;
    final ok = status == null
        ? await _api.removeFromReadlist(key)
        : await _api.setReadlistStatus(key, status,
            title: d?.title, thumbnail: d?.thumbnail);
    if (isClosed) return ok;
    if (!ok) {
      AppNotice.show(
          title: 'Readlist',
          message: 'Couldn’t update your readlist. Try again.',
          icon: Icons.error_outline);
      return false;
    }
    final wasListed = readlistEntry != null;
    await refreshReadlist();
    if (status == null) {
      unawaited(_setTopic(mangaTopicForSlug(key), false));
      AppNotice.show(
          title: 'Readlist',
          message: 'Removed from your readlist',
          icon: Icons.bookmark_rounded);
    } else {
      if (!wasListed && (readlistEntry?.notify ?? true)) {
        unawaited(_setTopic(mangaTopicForSlug(key), true));
      }
      AppNotice.show(
          title: 'Readlist',
          message: 'Saved: ${readStatusLabel(status)}',
          icon: Icons.bookmark_rounded);
    }
    return true;
  }

  /// 1–10, or null to clear. Optimistic; rolls back when the server refuses.
  Future<void> setScore(int? value) async {
    if (!requireSignIn() || readlistBusy.value) return;
    final previous = score;
    readlistBusy.value = true;
    scoreOverride.value = value;
    scoreOverridden.value = true;
    final ok = await _api.setReadlistScore(slug, value);
    if (isClosed) return;
    readlistBusy.value = false;
    if (!ok) {
      scoreOverride.value = previous;
      AppNotice.show(
          title: 'Score',
          message: 'Couldn’t save your score. Try again.',
          icon: Icons.error_outline);
      return;
    }
    unawaited(refreshReadlist());
  }

  /// Flips new-chapter alerts for this title, and the device's FCM topic
  /// with them. Optimistic; rolls back when the server refuses.
  Future<void> toggleNotify() async {
    if (!requireSignIn() || readlistBusy.value) return;
    final current = notify;
    final next = !current;
    readlistBusy.value = true;
    notifyOverride.value = next;
    final v = await _api.setReadlistNotify(slug, next);
    if (isClosed) return;
    readlistBusy.value = false;
    if (v == null) {
      notifyOverride.value = current;
      AppNotice.show(
          title: 'Alerts',
          message: 'Couldn’t update alerts. Try again.',
          icon: Icons.error_outline);
      return;
    }
    notifyOverride.value = v;
    unawaited(_setTopic(mangaTopicForSlug(slug), v));
    AppNotice.show(
        title: 'Alerts',
        message: v
            ? 'You’ll be notified about new chapters'
            : 'New-chapter alerts off for this title',
        icon: Icons.notifications_active);
    unawaited(refreshReadlist());
  }
}
