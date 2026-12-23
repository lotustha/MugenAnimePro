import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'dart:async';

import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

// ---- reader route arguments ----------------------------------------------

/// What the reader route receives as `Get.arguments`: enough context to
/// render the top bar, resume, and re-derive next/prev. Travels as the object
/// itself or as its JSON map ([toJson] / [MangaReaderContext.from]).
class MangaReaderContext {
  /// The chapter to open (`<slug>/<chapter-slug>`).
  final String chapterId;
  final String displayTitle;
  final String chapterTitle;
  final String? slug;

  /// 0-based page index to resume at; null = start (or the local hint).
  final int? pageIndex;
  final String? thumbnail;

  const MangaReaderContext({
    required this.chapterId,
    required this.displayTitle,
    this.chapterTitle = '',
    this.slug,
    this.pageIndex,
    this.thumbnail,
  });

  Map<String, dynamic> toJson() => {
        'chapterId': chapterId,
        'title': displayTitle,
        'chapter': chapterTitle,
        'slug': slug,
        if (pageIndex != null && pageIndex! > 0) 'pageIndex': pageIndex,
        if (thumbnail != null && thumbnail!.isNotEmpty) 'thumbnail': thumbnail,
      };

  /// Accepts a [MangaReaderContext], its JSON map, or null / anything else
  /// (a context with no chapter, which the reader treats as an error state).
  static MangaReaderContext from(Object? args) {
    if (args is MangaReaderContext) return args;
    if (args is Map) {
      final page = args['pageIndex'];
      final slug = args['slug']?.toString();
      final thumb = args['thumbnail']?.toString();
      return MangaReaderContext(
        chapterId: (args['chapterId'] ?? '').toString(),
        displayTitle: (args['title'] ?? 'Reader').toString(),
        chapterTitle: (args['chapter'] ?? '').toString(),
        slug: slug == null || slug.isEmpty ? null : slug,
        pageIndex: page is int ? page : int.tryParse('${page ?? ''}'),
        thumbnail: thumb == null || thumb.isEmpty ? null : thumb,
      );
    }
    return const MangaReaderContext(chapterId: '', displayTitle: 'Reader');
  }
}

/// The title slug inside a chapter id (`<slug>/<chapter-slug>` → `<slug>`),
/// so a reader opened without a slug can still find its chapter list. Null
/// for any other id shape.
String? slugFromChapterId(String chapterId) {
  final i = chapterId.indexOf('/');
  return i > 0 && i < chapterId.length - 1 ? chapterId.substring(0, i) : null;
}

/// Opens the reader. [replace] swaps the current route (chapter → chapter)
/// so chaining through a series doesn't stack a reader per chapter.
/// Completes when the reader route is popped (the detail page refreshes its
/// resume point then), or at once with null when the chapter was not opened.
///
/// Every chapter opens through here, so this is where the rewarded-ad gate
/// stands ([MangaChapterGate], the episode's rule): a free reader outside the
/// 45-minute window is asked for a short video (or VIP) first, after the
/// chapter's pages are known to exist. [automatic] is the reader's
/// auto-advance, which never raises the dialog. [beforeOpen] runs only once
/// the chapter is actually opening (records the last chapter, flushes the
/// previous chapter's progress). [stillWanted] is false once the caller has
/// gone (the reader that was advancing was closed).
///
/// [downloaded] is a chapter opened from the downloads list or the offline
/// home: it was paid for with one video when it was downloaded (the anime
/// download's model), so it opens free, offline or online, with no gate.
/// Any other entry point gets the same for a chapter that turns out to be
/// completely downloaded ([isChapterDownloadedComplete]).
Future<dynamic> openMangaReader({
  required String chapterId,
  required String title,
  required String chapterTitle,
  String? slug,
  int? pageIndex,
  String? thumbnail,
  bool replace = false,
  bool automatic = false,
  bool downloaded = false,
  FutureOr<void> Function()? beforeOpen,
  bool Function()? stillWanted,
}) async {
  final args = MangaReaderContext(
    chapterId: chapterId,
    displayTitle: title,
    chapterTitle: chapterTitle,
    slug: slug ?? slugFromChapterId(chapterId),
    pageIndex: pageIndex,
    thumbnail: thumbnail,
  ).toJson();

  // An adult title while 18+ mode is off opens only after the 18+ question
  // is answered Yes. Downloaded chapters too: the mode is the viewer's rule.
  final adultSlug = slug ?? slugFromChapterId(chapterId) ?? '';
  if (MangaAdultGate.instance.blocks(adultSlug)) {
    if (automatic || !await MangaAdultGate.instance.allow(adultSlug)) {
      return null;
    }
  }

  Future<dynamic>? pushed;
  Future<void> open() async {
    await beforeOpen?.call();
    // preventDuplicates off: chapter → chapter replaces the reader route with
    // another reader route, which GetX would otherwise drop as a duplicate.
    pushed = replace
        ? Get.offNamed(Routes.READ_MANGA_PAGE,
            arguments: args, preventDuplicates: false)
        : Get.toNamed(Routes.READ_MANGA_PAGE, arguments: args);
  }

  var gate = downloaded ? null : MangaChapterGate.resolve();
  // A chapter already downloaded (every page on disk) opens free from any
  // entry point, as the downloads list's does: it was paid for with one video
  // when it was downloaded. Asked only when a gate would otherwise stand.
  if (gate != null && await isChapterDownloadedComplete(chapterId)) {
    gate = null;
  }
  if (gate == null) {
    await open();
    return pushed;
  }
  // One chapter start at a time: a second tap while the first is still at
  // the page check, the dialog or the ad would ask for a second video.
  if (_chapterStartInFlight) return null;
  _chapterStartInFlight = true;
  try {
    await gate.start(
      ticket: ChapterUnlockTicket(
        chapterId: chapterId,
        title: title,
        chapterTitle: chapterTitle,
        thumbnail: thumbnail,
      ),
      automatic: automatic,
      open: open,
      stillWanted: stillWanted,
    );
  } finally {
    _chapterStartInFlight = false;
  }
  return pushed;
}

bool _chapterStartInFlight = false;

/// FCM topic for a title's new-chapter alerts. Must match the server's
/// `mangaTopicForSlug` (manga_user.php): `manga_` + the slug with `-` → `_`.
String mangaTopicForSlug(String slug) => 'manga_${slug.replaceAll('-', '_')}';

// ---- chapter ordering ----------------------------------------------------

/// Chapter number from a title like "Chapter 12.5".
double? chapterNumberFromTitle(String title) {
  final m = RegExp(r'(\d+(\.\d+)?)').firstMatch(title);
  return m == null ? null : double.tryParse(m.group(0)!);
}

double? chapterNumberOf(MangaChapter c) =>
    c.number ?? chapterNumberFromTitle(c.title);

/// Chapters oldest → newest. Upstream order isn't guaranteed, so sort by the
/// chapter number; unnumbered extras go last, keeping their upstream order.
List<MangaChapter> orderedChapters(List<MangaChapter> chapters) {
  final indexed = [
    for (var i = 0; i < chapters.length; i++)
      (i: i, c: chapters[i], n: chapterNumberOf(chapters[i])),
  ]..sort((a, b) {
      final x = a.n, y = b.n;
      if (x != null && y != null && x != y) return x.compareTo(y);
      if (x == null && y != null) return 1;
      if (x != null && y == null) return -1;
      return a.i.compareTo(b.i);
    });
  return [for (final e in indexed) e.c];
}

/// The chapter after [currentChapterId] by number (not array position, which
/// may run either direction upstream). Null at the end or when unknown.
MangaChapter? nextChapter(
        List<MangaChapter> chapters, String currentChapterId) =>
    _neighbour(chapters, currentChapterId, forward: true);

/// The chapter before [currentChapterId] by number.
MangaChapter? prevChapter(
        List<MangaChapter> chapters, String currentChapterId) =>
    _neighbour(chapters, currentChapterId, forward: false);

MangaChapter? _neighbour(List<MangaChapter> chapters, String id,
    {required bool forward}) {
  final cur = chapters.where((c) => c.id == id).firstOrNull;
  if (cur == null) return null;
  final curNum = chapterNumberOf(cur);
  if (curNum == null) return null;
  MangaChapter? best;
  double? bestNum;
  for (final c in chapters) {
    final n = chapterNumberOf(c);
    if (n == null || c.id == id) continue;
    if (forward ? n <= curNum : n >= curNum) continue;
    if (bestNum == null || (forward ? n < bestNum : n > bestNum)) {
      best = c;
      bestNum = n;
    }
  }
  return best;
}

/// "12" / "115.6" — drops the ".0" a float number would otherwise carry.
String? chapterNumLabel(MangaChapter c) {
  final n = c.number;
  if (n == null) return null;
  return n == n.truncateToDouble() ? '${n.toInt()}' : '$n';
}

/// "Ch 12" for buttons; falls back to the full title.
String chapterShortLabel(MangaChapter c) {
  final n = chapterNumLabel(c);
  return n == null ? c.title : 'Ch $n';
}

/// "Manhwa" from "manhwa"; "One-shot" from "one-shot".
String titleCaseWord(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

/// Label for a readlist status value.
String readStatusLabel(String s) => switch (s) {
      'reading' => 'Reading',
      'plan_to_read' => 'Plan to read',
      'completed' => 'Completed',
      'on_hold' => 'On hold',
      'dropped' => 'Dropped',
      _ => s,
    };
