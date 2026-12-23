import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// What is on this device, and what is still on its way to it.
class DownloadsEntryCounts {
  const DownloadsEntryCounts({
    this.episodes = 0,
    this.chapters = 0,
    this.downloading = 0,
    this.unfinished = 0,
  });

  /// Episodes saved, ready to play with no network.
  final int episodes;

  /// Manga chapters saved. They are on the same Downloads page.
  final int chapters;

  /// Episodes and chapters queued or downloading right now.
  final int downloading;

  /// Episodes that are paused or failed, and chapters that failed: listed
  /// on the Downloads page, not on this device, and nothing is fetching
  /// them.
  final int unfinished;

  bool get running => downloading > 0;

  /// The counts of [items], plus the manga downloader's own three figures.
  /// A paused or failed episode is neither saved nor on its way: it is
  /// unfinished.
  factory DownloadsEntryCounts.of(
    Iterable<DownloadItem> items, {
    int chapters = 0,
    int chaptersActive = 0,
    int chaptersFailed = 0,
  }) {
    var episodes = 0;
    var active = chaptersActive;
    var unfinished = chaptersFailed;
    for (final item in items) {
      switch (item.status) {
        case DownloadStatus.done:
          episodes++;
        case DownloadStatus.queued:
        case DownloadStatus.fetching:
        case DownloadStatus.downloading:
          active++;
        case DownloadStatus.paused:
        case DownloadStatus.failed:
          unfinished++;
      }
    }
    return DownloadsEntryCounts(
      episodes: episodes,
      chapters: chapters,
      downloading: active,
      unfinished: unfinished,
    );
  }
}

/// The line under "Downloads" on My List.
///
/// "12 episodes saved", "12 episodes · 5 chapters saved", and with
/// downloads running "12 episodes saved · 2 downloading" or
/// "12 episodes · 5 chapters saved · 2 downloading". Nothing saved and
/// nothing running is the invitation, unless paused or failed downloads
/// are all there is: then it is "3 unfinished", since the Downloads page
/// is not empty and an invitation would say it is. Beside anything saved
/// or running they are left out.
///
/// The row gives the line a second line where a phone is too narrow for
/// it (the invitation, at 360 dp wide). [tied] is the same words for that
/// row: a no-break space before the last word, so the second line is
/// "without internet" or "2 downloading" and never a word left on its own
/// or a count parted from its word. Only the last pair is tied, which
/// never costs the line a third line it would not have needed.
String downloadsEntrySubtitle({
  required int episodes,
  int chapters = 0,
  int downloading = 0,
  int unfinished = 0,
  bool tied = false,
}) {
  final tie = tied ? '\u00A0' : ' ';
  String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
  final saved = [
    if (episodes > 0) count(episodes, 'episode'),
    if (chapters > 0) count(chapters, 'chapter'),
  ];
  final running = '$downloading${tie}downloading';
  if (saved.isEmpty) {
    if (downloading > 0) return running;
    return unfinished > 0
        ? '$unfinished${tie}unfinished'
        : 'Save episodes to watch without${tie}internet';
  }
  final have = '${saved.join(' · ')} saved';
  return downloading > 0 ? '$have · $running' : have;
}

/// The way from My List to the Downloads page, as a row nobody misses.
///
/// The download icon in the app bar is one 24 dp glyph among three and says
/// nothing about what is behind it. This is the same destination with what
/// is saved on it, there whether the phone is online or not.
///
/// It costs a count: the figures come from the lists the two downloaders
/// already keep in memory ([DownloadService.items],
/// [MangaDownloads.shownChapterCounts]). Nothing is read from disk, and a
/// download's percent repaints the line at the bottom of the card only.
/// They count what the Downloads page lists: a download the 18+ lock hides
/// there is not in these numbers either.
class MyListDownloadsEntry extends StatelessWidget {
  const MyListDownloadsEntry({
    super.key,
    this.downloads,
    this.manga,
    this.onTap,
  });

  /// The episode downloader; the registered one when null. A test passes
  /// its own.
  final DownloadService? downloads;

  /// The manga downloader; the registered one when null.
  final MangaDownloads? manga;

  /// Opens the Downloads page when null.
  final VoidCallback? onTap;

  static void _openDownloads() => Get.toNamed(Routes.DOWNLOADS);

  @override
  Widget build(BuildContext context) {
    final dl = downloads ??
        (Get.isRegistered<DownloadService>()
            ? Get.find<DownloadService>()
            : null);
    final chapters = manga ??
        (Get.isRegistered<MangaDownloads>()
            ? Get.find<MangaDownloads>()
            : null);
    final gutter = pageGutter(context);

    // An Obx with nothing reactive to read is an error in GetX, so with
    // neither downloader running the row is drawn as it is.
    final Widget card = dl == null && chapters == null
        ? _card(const DownloadsEntryCounts(), null)
        : Obx(() {
            final manga = chapters?.shownChapterCounts;
            return _card(
              DownloadsEntryCounts.of(
                dl?.shownItems ?? const <DownloadItem>[],
                chapters: manga?.saved ?? 0,
                chaptersActive: manga?.active ?? 0,
                chaptersFailed: manga?.failed ?? 0,
              ),
              dl,
            );
          });

    return Padding(
      // First under the app bar, 8 below it. The profile card, next, keeps
      // 8 above itself: the gap between the two cards.
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
      // On a tablet a centred column, as the profile card is.
      child: CenteredColumn(child: card),
    );
  }

  Widget _card(DownloadsEntryCounts counts, DownloadService? dl) {
    String line({bool tied = false}) => downloadsEntrySubtitle(
          episodes: counts.episodes,
          chapters: counts.chapters,
          downloading: counts.downloading,
          unfinished: counts.unfinished,
          tied: tied,
        );
    final subtitle = line();
    final open = onTap ?? _openDownloads;
    return Semantics(
      button: true,
      label: 'Downloads. $subtitle',
      onTap: open,
      excludeSemantics: true,
      child: KiroSurfaceCard(
        padding: EdgeInsets.zero,
        onTap: open,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(KiroTokens.gutterMd),
              child: Row(
                children: [
                  // As wide as the profile card's avatar, so the two cards'
                  // titles start on one line.
                  const SizedBox(
                    width: 48,
                    child: Center(child: _DownloadMark()),
                  ),
                  const SizedBox(width: KiroTokens.gutterMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Downloads',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KiroText.titleMd,
                        ),
                        const SizedBox(height: 2),
                        // Two lines, not one: on a 360 dp phone the
                        // invitation is 7 dp wider than this column, and
                        // larger system text takes the counts over too.
                        // The card grows by the line; nothing is cut.
                        Text(
                          line(tied: true),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: kKiroRowSubtitle.copyWith(
                              fontFeatures: KiroText.tabular),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: KiroTokens.gutterXs),
                  const Icon(Icons.chevron_right_rounded,
                      color: KiroTokens.onSurfaceVariant),
                ],
              ),
            ),
            if (counts.running)
              // Along the card's foot, inside its hairline, and over the
              // row: the card is no taller while something downloads. In
              // its own layer, so the moving line of a download still being
              // prepared repaints these 2 dp each frame and not the card.
              Positioned(
                left: 1,
                right: 1,
                bottom: 1,
                child: RepaintBoundary(child: _ActivityLine(downloads: dl)),
              ),
          ],
        ),
      ),
    );
  }
}

/// The download arrow in a circle of the accent at 12%.
class _DownloadMark extends StatelessWidget {
  const _DownloadMark();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration:
          BoxDecoration(color: kKiroPrimarySoft, shape: BoxShape.circle),
      child: SizedBox(
        width: 40,
        height: 40,
        child:
            Icon(Icons.download_rounded, size: 22, color: KiroTokens.primary),
      ),
    );
  }
}

/// The running download, as a 2 dp line: how far the episode is (the figure
/// the Downloads page draws under its row), or a moving line while it is
/// still being prepared and for a manga chapter, which has no such figure.
///
/// The moving line moves only while My List is the tab on screen. The shell
/// keeps this page built behind the other tabs and does not stop a hidden
/// tab's tickers, so the line would otherwise ask for a frame every vsync
/// for as long as a chapter downloads, with nobody looking at it.
class _ActivityLine extends StatelessWidget {
  const _ActivityLine({required this.downloads});
  final DownloadService? downloads;

  @override
  Widget build(BuildContext context) {
    final dl = downloads;
    return TickerMode(
      enabled: Visibility.of(context),
      child: dl == null
          ? const KiroProgressBar(value: null, height: 2)
          : Obx(() {
              final p = dl.progress.isEmpty ? 0.0 : dl.progress.values.first;
              return KiroProgressBar(value: p > 0 ? p : null, height: 2);
            }),
    );
  }
}
