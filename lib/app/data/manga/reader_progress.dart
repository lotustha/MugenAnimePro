import 'dart:async';

import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

typedef ProgressSender = Future<MangaProgressResult?> Function(
    MangaProgressUpdate update);

/// Reader → server progress, kept free of widgets so it can be unit-tested.
///
/// * [update] records the visible page (1-based here; sent 0-based). The first change after a
///   send arms a [interval] timer; further changes ride the same timer, so
///   while the reader keeps turning pages a save goes out about every
///   [interval], never once per page.
/// * Reaching the last page sends `completed: true` immediately, once.
/// * [flush] sends whatever is pending now (chapter switch, exit).
class ReaderProgressSaver {
  final String slug;
  final String chapterId;

  // Mutable: the reader may only learn these once the detail loads.
  double? chapterNumber;
  String? title;
  String? thumbnail;
  final ProgressSender send;

  /// When given, every send also records the position here so resume works
  /// signed out / offline.
  final MangaLocal? local;
  final Duration interval;

  /// Every non-null server response (the reader shows an XP toast from it).
  final void Function(MangaProgressResult result)? onResult;

  ReaderProgressSaver({
    required this.slug,
    required this.chapterId,
    required this.send,
    this.local,
    this.chapterNumber,
    this.title,
    this.thumbnail,
    this.interval = const Duration(seconds: 3),
    this.onResult,
  });

  int _page = 0;
  int _total = 0;
  int _sentPage = 0;
  bool _completeSent = false;
  bool _disposed = false;
  Timer? _timer;

  int get page => _page;
  int get totalPages => _total;
  bool get completed => _completeSent;

  /// Whether a save is armed but not yet sent.
  bool get hasPending => _timer?.isActive ?? false;

  /// The viewer is on [page] (1-based) of [totalPages].
  void update(int page, int totalPages) {
    if (_disposed || totalPages <= 0) return;
    final p = page.clamp(1, totalPages);
    if (p == _page && totalPages == _total) return;
    _page = p;
    _total = totalPages;
    if (p >= totalPages) {
      markComplete();
      return;
    }
    if (p == _sentPage) return;
    _timer ??= Timer(interval, () {
      _timer = null;
      flush();
    });
  }

  /// The chapter's end was reached (last page or the end card). Sends
  /// `completed: true` once per chapter; later calls are no-ops.
  Future<MangaProgressResult?> markComplete() {
    if (_disposed || _completeSent || _total <= 0) return Future.value(null);
    _page = _total;
    _completeSent = true;
    _cancelTimer();
    return _send(completed: true);
  }

  /// Send the pending position now, if it differs from the last one sent.
  Future<MangaProgressResult?> flush() {
    _cancelTimer();
    if (_disposed || _page <= 0 || _page == _sentPage) {
      return Future.value(null);
    }
    return _send(completed: false);
  }

  /// Flushes, then stops accepting updates.
  Future<MangaProgressResult?> dispose() {
    final f = flush();
    _disposed = true;
    return f;
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<MangaProgressResult?> _send({required bool completed}) async {
    _sentPage = _page;
    final update = MangaProgressUpdate(
      slug: slug,
      chapterId: chapterId,
      chapterNumber: chapterNumber,
      // Internally 1-based ("page 3 of 20"); the server stores 0-based.
      page: _page - 1,
      totalPages: _total,
      completed: completed,
      title: title,
      thumbnail: thumbnail,
    );
    // Local first: the hint must survive an offline or failing [send].
    try {
      await local?.setLocalPosition(
          slug,
          MangaReadPosition(
              chapterId: chapterId, page: update.page, totalPages: _total));
      await local?.setLastChapter(slug, chapterId);
    } catch (_) {}
    MangaProgressResult? r;
    try {
      r = await send(update);
    } catch (_) {
      r = null;
    }
    if (r != null) onResult?.call(r);
    return r;
  }
}

/// Current page for a vertical strip from the visible items' leading /
/// trailing edges (fractions of the viewport, as scrollable_positioned_list
/// reports them). The page is the one crossing a line 40% down the screen;
/// once the last page's bottom is on screen it counts as the last page, so
/// a short final page can still complete the chapter. Returns a 0-based
/// index, or null when no page is visible.
int? visiblePageIndex(
    Iterable<({int index, double leading, double trailing})> items,
    int pageCount) {
  if (pageCount <= 0) return null;
  final pages = items.where((e) => e.index < pageCount).toList();
  if (pages.isEmpty) {
    // Only the footer is visible: the chapter has been scrolled past.
    return items.any((e) => e.index >= pageCount) ? pageCount - 1 : null;
  }
  final last = pages.where((e) => e.index == pageCount - 1).firstOrNull;
  if (last != null && last.trailing <= 1.0) return pageCount - 1;
  const line = 0.4;
  for (final e in pages) {
    if (e.leading <= line && e.trailing > line) return e.index;
  }
  pages.sort((a, b) => a.index.compareTo(b.index));
  return pages.first.index;
}
