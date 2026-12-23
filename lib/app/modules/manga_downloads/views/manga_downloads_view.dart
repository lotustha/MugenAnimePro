import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/modules/manga_downloads/controllers/manga_downloads_controller.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

Future<bool> _confirm(BuildContext context,
    {required String title, required String body}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: KiroTokens.surfaceContainerHigh,
      title: Text(title, style: const TextStyle(color: KiroTokens.onSurface)),
      content: Text(body, style: kKiroDialogAction),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: kKiroDialogDanger)),
      ],
    ),
  );
  return ok ?? false;
}

/// `MANGA_DOWNLOADS`: one title's downloaded chapters. Read a saved chapter
/// offline, retry a failed one, delete. Port of mugen_app's
/// `MangaDownloadsScreen`.
class MangaDownloadsView extends StatefulWidget {
  /// Defaults to the route's `Get.arguments`.
  final String? slug;
  const MangaDownloadsView({super.key, this.slug});

  @override
  State<MangaDownloadsView> createState() => _MangaDownloadsViewState();
}

class _MangaDownloadsViewState extends State<MangaDownloadsView> {
  late final String _slug =
      widget.slug ?? mangaDownloadsSlugFrom(Get.arguments);
  late final MangaDownloadsController c =
      Get.isRegistered<MangaDownloadsController>(tag: _slug)
          ? Get.find<MangaDownloadsController>(tag: _slug)
          : Get.put(MangaDownloadsController(slug: _slug), tag: _slug);

  Future<void> _deleteAll(BuildContext context) async {
    final saved = c.summary?.saved ?? 0;
    if (!await _confirm(
      context,
      title: 'Delete ${c.title}?',
      body: saved > 0
          ? '$saved saved chapter${saved == 1 ? '' : 's'} and every queued '
              'one will be removed from this device.'
          : 'Every queued chapter will be removed.',
    )) {
      return;
    }
    HapticFeedback.mediumImpact();
    await c.deleteAll();
    if (context.mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final rows = c.chapters;
      final summary = c.summary;
      return KiroPage(
          child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(
          title: c.title,
          actions: [
            if (rows.isNotEmpty)
              IconButton(
                tooltip: 'Delete all',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: () => _deleteAll(context),
              ),
          ],
        ),
        body: rows.isEmpty
            ? const KiroEmptyState(
                icon: Icons.download_for_offline_outlined,
                title: 'No chapters downloaded for this title.')
            : LayoutBuilder(
                builder: (context, box) {
                  // On a tablet the rows are a centred column. The list
                  // keeps the page's width and pads itself instead (see
                  // columnInset), so it scrolls from the margins too.
                  final side = context.isTabletUi
                      ? columnInset(context, box.maxWidth,
                          maxWidth: kListColumnMaxWidth)
                      : pageGutter(context) - 4;
                  return ListView.builder(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 24),
                    itemCount: rows.length + (summary == null ? 0 : 1),
                    itemBuilder: (_, i) {
                      if (summary != null) {
                        if (i == 0) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                            child: Text(mangaDlSummary(summary),
                                style: kKiroCaption),
                          );
                        }
                        i -= 1;
                      }
                      return MangaChapterDownloadRow(
                          key: ValueKey('manga-dl-row-${rows[i].id}'),
                          c: c,
                          chapter: rows[i]);
                    },
                  );
                },
              ),
      ));
    });
  }
}

/// The status pill's colour and text.
(Color, String) mangaDownloadPill(MangaDlState s) => switch (s.phase) {
      MangaDlPhase.done => (KiroTokens.onSurfaceVariant, 'Saved'),
      MangaDlPhase.failed => (KiroTokens.error, 'Failed'),
      MangaDlPhase.downloading => (KiroTokens.onSurfaceVariant, 'Downloading'),
      MangaDlPhase.queued => (KiroTokens.onSurfaceVariant, 'Queued'),
      MangaDlPhase.none => (KiroTokens.onSurfaceVariant, ''),
    };

/// One downloaded / downloading chapter. Watches only its own state.
class MangaChapterDownloadRow extends StatelessWidget {
  final MangaDownloadsController c;
  final MangaDlChapter chapter;
  const MangaChapterDownloadRow(
      {super.key, required this.c, required this.chapter});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final s = c.downloads.status(chapter.id).value;
      final (color, pill) = mangaDownloadPill(s);
      final detail = s.isDone
          ? [
              if (chapter.files.isNotEmpty) '${chapter.files.length} pages',
              if (chapter.bytes > 0) formatDlBytes(chapter.bytes),
            ].join(' · ')
          : s.isFailed
              ? MangaDlError.label(s.error)
              : s.isDownloading
                  ? '${(s.progress * 100).round()}%'
                  : '';
      final label = chapter.title.isEmpty ? 'Chapter' : chapter.title;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: s.isDone ? () => c.open(chapter) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Icon(
                          s.isDone
                              ? Icons.chrome_reader_mode_outlined
                              : Icons.downloading_rounded,
                          color: KiroTokens.onSurfaceVariant,
                          size: 22),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.titleMd),
                            const SizedBox(height: 2),
                            Row(children: [
                              if (pill.isNotEmpty)
                                Text(pill,
                                    style: kKiroRowSubtitle.copyWith(
                                        color: color)),
                              if (pill.isNotEmpty && detail.isNotEmpty)
                                const Text(' · ', style: kKiroRowSubtitle),
                              Flexible(
                                child: Text(detail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: kKiroRowSubtitle),
                              ),
                            ]),
                          ],
                        ),
                      ),
                      if (s.isFailed)
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded,
                              color: KiroTokens.onSurface),
                          tooltip: 'Retry',
                          onPressed: () => c.retry(chapter),
                        )
                      else if (s.isDone)
                        IconButton(
                          icon: const Icon(Icons.menu_book_rounded,
                              color: KiroTokens.onSurface),
                          tooltip: 'Read offline',
                          onPressed: () => c.open(chapter),
                        ),
                      IconButton(
                        icon: Icon(
                            s.isDone
                                ? Icons.delete_outline
                                : Icons.close_rounded,
                            color: KiroTokens.onSurfaceVariant),
                        tooltip: s.isDone ? 'Delete' : 'Remove',
                        onPressed: () async {
                          if (s.isDone &&
                              !await _confirm(context,
                                  title: 'Delete this chapter?',
                                  body:
                                      '$label will be removed from this device.')) {
                            return;
                          }
                          HapticFeedback.mediumImpact();
                          await c.delete(chapter);
                        },
                      ),
                    ],
                  ),
                  if (s.isDownloading)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(36, 4, 10, 4),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: s.progress == 0 ? null : s.progress,
                          minHeight: 4,
                          backgroundColor: KiroTokens.outlineVariant,
                          valueColor:
                              const AlwaysStoppedAnimation(KiroTokens.primary),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
