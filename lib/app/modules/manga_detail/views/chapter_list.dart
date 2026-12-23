import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

// One formatter for every chapter row, not one per row per build.
final _shortDate = DateFormat('MMM d, y');

String mangaShortDate(DateTime d) => _shortDate.format(d.toLocal());

/// Why there is nothing to read: a licensed title (only externally hosted
/// chapters), a title the server won't serve, or simply no chapters yet.
class MangaNoChapters extends StatelessWidget {
  final String? reason;

  /// The server refused the title outright (adult or unknown upstream).
  final bool unavailable;
  const MangaNoChapters({super.key, this.reason, this.unavailable = false});

  @override
  Widget build(BuildContext context) {
    final licensed = reason == 'licensed_external';
    final (icon, text) = unavailable
        ? (
            Icons.block_outlined,
            'This title isn’t available on $kAppName. It may have been '
                'removed, or it isn’t something we can show here.'
          )
        : licensed
            ? (
                Icons.lock_outline,
                'This title is officially licensed, so its chapters are '
                    'published on the publisher’s own platform and can’t be '
                    'read here.'
              )
            : (
                Icons.hourglass_empty,
                'No chapters are available for this title yet.'
              );
    return Column(
      key: const ValueKey('manga-no-chapters'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Chapters'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: KiroTokens.surfaceContainer.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: KiroTokens.onSurfaceVariant, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text,
                    style: const TextStyle(
                        color: KiroTokens.onSurfaceVariant, height: 1.35)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Chapter list with the anime episode picker's controls: newest/oldest sort,
/// a number/title filter, and 100-chapter range tabs for long series.
///
/// A sliver: the header (count, sort, filter field, range tabs), then the
/// rows as a lazy list, so only the rows near the screen are built. A range
/// is 100 rows and a filter can match every chapter of a long series.
class MangaChapterSection extends StatefulWidget {
  /// Oldest → newest.
  final List<MangaChapter> chapters;
  final String? lastReadId;

  /// Chapters the server says this viewer finished (ticks).
  final Set<String> readIds;
  final void Function(MangaChapter) onRead;

  /// Offline downloads: with [downloads] set, each row gets a download icon
  /// ([onDownload]) and the header a "download all" menu ([onDownloadAll]
  /// answers how many chapters it queued).
  final MangaDownloads? downloads;
  final void Function(MangaChapter)? onDownload;
  final Future<int?> Function({bool unreadOnly})? onDownloadAll;

  /// "Download all" is VIP only: a free reader sees it with a VIP lock.
  final bool downloadAllLocked;
  const MangaChapterSection({
    super.key,
    required this.chapters,
    required this.lastReadId,
    required this.onRead,
    this.readIds = const {},
    this.downloads,
    this.onDownload,
    this.onDownloadAll,
    this.downloadAllLocked = false,
  });

  @override
  State<MangaChapterSection> createState() => _MangaChapterSectionState();
}

class _MangaChapterSectionState extends State<MangaChapterSection> {
  static const _chunk = 100;

  // Newest first by default: for a manga you follow, the new chapter is the
  // one you came for.
  bool _sortDesc = true;
  String _q = '';

  /// Offset into the DISPLAY order of the range being shown.
  int _chunkStart = 0;

  List<MangaChapter> get _display =>
      _sortDesc ? widget.chapters.reversed.toList() : widget.chapters;

  @override
  void initState() {
    super.initState();
    _focusLastRead();
  }

  @override
  void didUpdateWidget(covariant MangaChapterSection old) {
    super.didUpdateWidget(old);
    // The resume point arrives async (server reads) — follow it unless the
    // viewer is already browsing ranges themselves.
    if (old.lastReadId == null && widget.lastReadId != null) _focusLastRead();
  }

  /// Open on the range holding the chapter being read, so its "Continue" row
  /// is on screen rather than on a tab nobody is looking at.
  void _focusLastRead() {
    final i = _display.indexWhere((c) => c.id == widget.lastReadId);
    _chunkStart = i >= 0 ? (i ~/ _chunk) * _chunk : 0;
  }

  List<({String label, int start})> _ranges(List<MangaChapter> display) {
    if (display.length <= _chunk) return const [];
    return [
      for (var i = 0; i < display.length; i += _chunk)
        (
          label: '${chapterNumLabel(display[i]) ?? '?'}–'
              '${chapterNumLabel(display[(i + _chunk).clamp(0, display.length) - 1]) ?? '?'}',
          start: i,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final display = _display;
    final ranges = _ranges(display);
    final q = _q.trim().toLowerCase();
    final searching = q.isNotEmpty;
    final list = searching
        ? display.where((c) => c.title.toLowerCase().contains(q)).toList()
        : ranges.isEmpty
            ? display
            : display.sublist(
                _chunkStart, (_chunkStart + _chunk).clamp(0, display.length));
    final readCount =
        widget.chapters.where((c) => widget.readIds.contains(c.id)).length;

    final header = Column(
      key: const ValueKey('manga-chapters'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Expanded title, Flexible count: with the download menu the row
            // is full on a narrow phone or at a large text size.
            const Expanded(child: SectionHeader(title: 'Chapters')),
            Flexible(
              child: Text(
                  readCount > 0
                      ? '$readCount/${display.length} read'
                      : '${display.length}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: KiroTokens.onSurfaceVariant,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: _sortDesc ? 'Newest first' : 'Oldest first',
              visualDensity: VisualDensity.compact,
              icon: Icon(_sortDesc ? Icons.arrow_downward : Icons.arrow_upward,
                  size: 18, color: KiroTokens.onSurfaceVariant),
              onPressed: () => setState(() {
                _sortDesc = !_sortDesc;
                // Ranges are offsets into the display order, which just
                // flipped — re-find the reading position.
                _focusLastRead();
              }),
            ),
            if (widget.downloads != null && widget.onDownloadAll != null)
              _DownloadAllMenu(
                onDownloadAll: widget.onDownloadAll!,
                locked: widget.downloadAllLocked,
              ),
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          onChanged: (v) => setState(() => _q = v),
          style: const TextStyle(color: KiroTokens.onSurface),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: KiroTokens.surfaceContainer,
            prefixIcon: const Icon(Icons.search,
                size: 18, color: KiroTokens.onSurfaceVariant),
            hintText: 'Filter chapters…',
            hintStyle: const TextStyle(color: KiroTokens.outline),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: KiroTokens.outlineVariant),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: KiroTokens.outlineVariant),
            ),
          ),
        ),
        if (ranges.isNotEmpty && !searching) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ranges.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final r = ranges[i];
                return KiroPill(
                  label: r.label,
                  filled: true,
                  selected: _chunkStart == r.start,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _chunkStart = r.start);
                  },
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('No chapters match.', style: kKiroDialogBody),
          ),
      ],
    );
    // The header is one box: a SliverToBoxAdapter keeps it mounted when it
    // is scrolled away, so the filter field keeps its text and focus. The
    // rows are built as they come near the screen.
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: header),
        if (list.isNotEmpty)
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final ch = list[i];
              return MangaChapterTile(
                chapter: ch,
                isContinue: ch.id == widget.lastReadId,
                isRead: widget.readIds.contains(ch.id),
                onTap: () => widget.onRead(ch),
                trailing: widget.downloads == null || widget.onDownload == null
                    ? null
                    : MangaChapterDownloadButton(
                        chapterId: ch.id,
                        downloads: widget.downloads!,
                        onDownload: () => widget.onDownload!(ch),
                      ),
              );
            },
          ),
      ],
    );
  }
}

class MangaChapterTile extends StatelessWidget {
  final MangaChapter chapter;
  final bool isContinue;
  final bool isRead;
  final VoidCallback onTap;

  /// Shown before the chevron (the download icon).
  final Widget? trailing;
  const MangaChapterTile({
    super.key,
    required this.chapter,
    required this.isContinue,
    required this.onTap,
    this.isRead = false,
    this.trailing,
  });

  /// The chapter number as the leading column shows it: "12", "12.5", or
  /// nothing when the chapter has no number.
  static String numberText(MangaChapter c) {
    final n = chapterNumberOf(c);
    if (n == null) return '';
    return n == n.truncateToDouble() ? '${n.toInt()}' : '$n';
  }

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (chapter.date != null) mangaShortDate(chapter.date!),
      if ((chapter.pages ?? 0) > 0) '${chapter.pages} pages',
    ].join(' · ');
    final sub =
        isContinue ? (meta.isEmpty ? 'Continue' : 'Continue · $meta') : meta;
    return Material(
      key: ValueKey('chapter-tile-${chapter.id}'),
      color: isContinue ? KiroTokens.surfaceContainer : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (isContinue)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Container(
                  key: ValueKey('continue-bar-${chapter.id}'),
                  width: 3,
                  color: KiroTokens.primary,
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 40,
                      child: Text(numberText(chapter),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KiroText.sectionTitle.copyWith(
                              fontSize: 16,
                              color: KiroTokens.onSurfaceVariant,
                              fontFeatures: KiroText.tabular)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                              chapter.title.isEmpty ? 'Chapter' : chapter.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KiroText.titleMd.copyWith(
                                  color: isRead
                                      ? KiroTokens.onSurfaceVariant
                                      : KiroTokens.onSurface)),
                          if (sub.isNotEmpty)
                            Text(sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: kKiroRowSubtitle),
                        ],
                      ),
                    ),
                    if (isRead)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(Icons.check_rounded,
                            key: ValueKey('read-tick-${chapter.id}'),
                            size: 18,
                            color: KiroTokens.onSurfaceVariant),
                      ),
                    if (trailing != null) trailing!,
                    const Icon(Icons.chevron_right_rounded,
                        color: KiroTokens.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Download all" / "Download all unread" for the chapter list's header.
class _DownloadAllMenu extends StatelessWidget {
  final Future<int?> Function({bool unreadOnly}) onDownloadAll;

  /// VIP only and this reader is not VIP: each item carries a VIP lock and
  /// tapping it explains, rather than downloads.
  final bool locked;
  const _DownloadAllMenu({required this.onDownloadAll, this.locked = false});

  Widget _item(String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(label,
                style: const TextStyle(color: KiroTokens.onSurface)),
          ),
          if (locked) ...[
            const SizedBox(width: 10),
            Icon(Icons.lock_outline_rounded,
                key: ValueKey('download-all-lock-$label'),
                size: 14,
                color: KiroTokens.onSurfaceVariant),
            const SizedBox(width: 3),
            const Text('VIP',
                style: TextStyle(
                    color: KiroTokens.onSurfaceVariant,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
          ],
        ],
      );

  Future<void> _run(BuildContext context, bool unreadOnly) async {
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final n = await onDownloadAll(unreadOnly: unreadOnly);
    // Turned down at the ad gate: it already said why, if anything.
    if (n == null) return;
    messenger?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(n == 0
          ? 'Nothing new to download'
          : 'Downloading $n chapter${n == 1 ? '' : 's'}'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<bool>(
      key: const ValueKey('manga-download-menu'),
      tooltip: 'Download',
      color: KiroTokens.surfaceContainerHigh,
      icon: const Icon(Icons.download_for_offline_outlined,
          size: 20, color: KiroTokens.onSurfaceVariant),
      onSelected: (unreadOnly) => _run(context, unreadOnly),
      itemBuilder: (_) => [
        PopupMenuItem(value: false, child: _item('Download all')),
        PopupMenuItem(value: true, child: _item('Download all unread')),
      ],
    );
  }
}

/// A chapter row's download icon: download, queued, progress, saved, or
/// failed (tap to retry). Keyed `chapter-dl-<id>-<state>`.
class MangaChapterDownloadButton extends StatelessWidget {
  final String chapterId;
  final MangaDownloads downloads;
  final VoidCallback onDownload;
  const MangaChapterDownloadButton({
    super.key,
    required this.chapterId,
    required this.downloads,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final s = downloads.status(chapterId).value;
      final Widget icon = switch (s.phase) {
        MangaDlPhase.none => const Icon(Icons.download_outlined,
            size: 20, color: KiroTokens.onSurfaceVariant),
        MangaDlPhase.queued => const Icon(Icons.schedule,
            size: 18, color: KiroTokens.onSurfaceVariant),
        MangaDlPhase.downloading => SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: s.progress == 0 ? null : s.progress,
              color: KiroTokens.primary,
            ),
          ),
        MangaDlPhase.done => const Icon(Icons.offline_pin,
            size: 20, color: KiroTokens.onSurfaceVariant),
        MangaDlPhase.failed =>
          const Icon(Icons.error_outline, size: 20, color: KiroTokens.error),
      };
      final tappable = s.isNone || s.isFailed;
      return IconButton(
        key: ValueKey('chapter-dl-$chapterId-${s.phase.name}'),
        visualDensity: VisualDensity.compact,
        tooltip: switch (s.phase) {
          MangaDlPhase.none => 'Download',
          MangaDlPhase.queued => 'Queued',
          MangaDlPhase.downloading => 'Downloading',
          MangaDlPhase.done => 'Downloaded',
          MangaDlPhase.failed => 'Retry download',
        },
        onPressed: tappable
            ? () {
                HapticFeedback.selectionClick();
                onDownload();
              }
            : null,
        icon: icon,
      );
    });
  }
}
