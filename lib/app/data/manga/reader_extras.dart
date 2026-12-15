import 'dart:async';
import 'dart:typed_data';

/// Pure helpers behind the reader extras (volume-key paging, tap zones,
/// next-chapter prefetch, saving pages). Kept free of widgets so they can be
/// unit-tested without pumping the reader.

/// A hardware volume key, as reported by the native side.
enum ReaderVolumeKey { up, down }

/// Parses the native event payload ('up' / 'down'); null for anything else.
ReaderVolumeKey? parseVolumeKey(Object? raw) => switch (raw) {
  'up' => ReaderVolumeKey.up,
  'down' => ReaderVolumeKey.down,
  _ => null,
};

/// Page-index delta for a volume key: down = next page, up = previous one.
///
/// Always in READING order, RTL included: the paged reader is a
/// `PageView(reverse: true)` in RTL, so index + 1 is already the page that
/// comes next for an RTL reader — only taps (which are about a side of the
/// screen) need flipping, see [tapTurnDelta].
int volumeTurnDelta(ReaderVolumeKey key) =>
    key == ReaderVolumeKey.down ? 1 : -1;

/// Paged mode tap zones: outer 30% turn the page, the middle returns null
/// (toggle the chrome). [fraction] is the tap x over the reader width. In RTL
/// the left edge goes FORWARD (index + 1), the right edge back.
int? tapTurnDelta(double fraction, {required bool rtl}) {
  if (fraction < 0.3) return rtl ? 1 : -1;
  if (fraction > 0.7) return rtl ? -1 : 1;
  return null;
}

/// The page a turn by [delta] from [current] lands on, or null when it would
/// leave the chapter. Valid targets are 0 … [pageCount] — index [pageCount]
/// is the end card that follows the last page.
int? pagedTurnTarget({
  required int current,
  required int pageCount,
  required int delta,
}) {
  if (pageCount <= 0) return null;
  final target = current + delta;
  if (target < 0 || target > pageCount) return null;
  return target;
}

/// Fraction of the viewport a volume key scrolls in vertical mode — a bit
/// under a screen, so a line of text cut at the bottom edge is still visible
/// at the top after the jump.
const verticalKeyScrollFraction = 0.85;

/// Vertical mode: pixels to scroll for a volume key (negative = up).
double verticalKeyScroll(ReaderVolumeKey key, double viewportHeight) {
  if (viewportHeight <= 0) return 0;
  final d = viewportHeight * verticalKeyScrollFraction;
  return key == ReaderVolumeKey.down ? d : -d;
}

/// How far into a chapter the reader must be before the next chapter is
/// prefetched.
const nextChapterPrefetchThreshold = 0.7;

/// Whether reaching 0-based [page] of [pageCount] should prefetch the next
/// chapter: once the pages read so far reach [threshold] of the chapter.
bool shouldPrefetchNext(
  int page,
  int pageCount, {
  double threshold = nextChapterPrefetchThreshold,
}) {
  if (pageCount <= 0 || page < 0) return false;
  return (page + 1) >= pageCount * threshold - 1e-9;
}

/// Whether the next chapter may be prefetched: always, unless the
/// viewer asked for Wi‑Fi only and the connection is metered (then nothing of
/// it is prefetched).
bool fullChapterPrefetchAllowed({
  required bool wifiOnly,
  required bool unmetered,
}) => !wifiOnly || unmetered;

/// Runs [task] over [items] with at most [concurrency] in flight. [cancel]
/// stops new tasks from starting (in-flight ones run to completion — a
/// network fetch can't be recalled — but their results are ignored).
class BoundedPrefetcher<T> {
  final int concurrency;
  final Future<void> Function(T item) task;
  bool _cancelled = false;

  BoundedPrefetcher({required this.task, this.concurrency = 3})
    : assert(concurrency > 0);

  bool get cancelled => _cancelled;

  void cancel() => _cancelled = true;

  /// Completes when every started task has finished (or immediately after
  /// the in-flight ones once cancelled). Task errors are swallowed: one bad
  /// page must not stop the rest.
  Future<void> run(Iterable<T> items) async {
    final queue = items.toList();
    var next = 0;
    Future<void> worker() async {
      while (!_cancelled && next < queue.length) {
        final item = queue[next++];
        try {
          await task(item);
        } catch (_) {}
      }
    }

    final n = queue.length < concurrency ? queue.length : concurrency;
    await Future.wait([for (var i = 0; i < n; i++) worker()]);
  }
}

/// File extension for image [bytes] from their magic number ('jpg' when
/// unknown — the CDN's pages are overwhelmingly JPEG).
String imageExtForBytes(Uint8List bytes) {
  bool starts(List<int> sig, [int offset = 0]) {
    if (bytes.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (starts(const [0x89, 0x50, 0x4E, 0x47])) return 'png';
  if (starts(const [0x47, 0x49, 0x46, 0x38])) return 'gif';
  if (starts(const [0x52, 0x49, 0x46, 0x46]) &&
      starts(const [0x57, 0x45, 0x42, 0x50], 8)) {
    return 'webp';
  }
  if (starts(const [0x66, 0x74, 0x79, 0x70], 4) &&
      (starts(const [0x61, 0x76, 0x69, 0x66], 8) ||
          starts(const [0x61, 0x76, 0x69, 0x73], 8))) {
    return 'avif';
  }
  return 'jpg';
}

/// MIME type for an extension from [imageExtForBytes].
String imageMimeForExt(String ext) => switch (ext) {
  'png' => 'image/png',
  'gif' => 'image/gif',
  'webp' => 'image/webp',
  'avif' => 'image/avif',
  _ => 'image/jpeg',
};
