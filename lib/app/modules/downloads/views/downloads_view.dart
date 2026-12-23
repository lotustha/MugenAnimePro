import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/image_headers.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/settings/views/settings_view.dart'
    show OfflineModeRow;
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';

import '../controllers/downloads_controller.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _danger = KiroTokens.error;

/// The side padding the search field, the pills and the list share, in a
/// page [width] wide: the page gutter on a phone; on a tablet whatever
/// centres a column of rows with thumbnails. The three line up, and the list
/// keeps the width of the page, so it scrolls from the margins too.
double _sideInset(BuildContext context, double width) =>
    columnInset(context, width, maxWidth: kListColumnMaxWidth);

/// Downloads library, grouped by anime with search + status filters.
///
/// A flat list stopped scaling once a user had episodes from several series;
/// grouping by anime, plus a search box and status chips, keeps it navigable.
class DownloadsView extends GetView<DownloadsController> {
  const DownloadsView({super.key});

  @override
  Widget build(BuildContext context) {
    return KiroPage(
        child: Scaffold(
      backgroundColor: KiroTokens.background,
      body: Column(
        children: [
          Obx(() {
            final used = controller.downloads.totalBytesUsed;
            return KiroPageAppBar(
              title: 'Downloads',
              caption: used > 0 ? DownloadsController.formatBytes(used) : null,
            );
          }),
          const _OfflineModeSwitch(),
          const _SearchBar(),
          const _FilterChips(),
          const SizedBox(height: 4),
          Expanded(
            child: Obx(() {
              // What is listed leaves out the titles the 18+ lock hides; one
              // line under the list says how many downloads that is, with
              // the way back.
              final total = controller.downloads.shownItems.length;
              final manga = mangaDownloadTitles();
              final hidden =
                  controller.downloads.hiddenCount + hiddenMangaChapters();
              final groups = controller.groups;
              if (groups.isEmpty && manga.isEmpty) {
                final empty = total > 0
                    ? const KiroEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Nothing matches',
                        body: 'Try a different search or filter',
                      )
                    : hidden > 0
                        ? const KiroEmptyState(
                            icon: Icons.download_for_offline_outlined,
                            title: 'Nothing to show here',
                          )
                        : const KiroEmptyState(
                            icon: Icons.download_for_offline_outlined,
                            title: 'No downloads yet',
                            body:
                                'Tap the download icon on any episode to\nsave it here and watch offline.',
                          );
                if (hidden == 0) return empty;
                return LayoutBuilder(builder: (context, box) {
                  final inset = _sideInset(context, box.maxWidth);
                  return Column(
                    children: [
                      Expanded(child: empty),
                      Padding(
                        padding: EdgeInsets.fromLTRB(inset, 0, inset,
                            24 + MediaQuery.paddingOf(context).bottom),
                        child: AdultHiddenNote(count: hidden),
                      ),
                    ],
                  );
                });
              }
              // Anime groups, then the Manga section (when anything of
              // manga is downloaded), then the line about hidden downloads.
              final hasManga = manga.isNotEmpty;
              final noteAt = groups.length + (hasManga ? 1 : 0);
              return LayoutBuilder(builder: (context, box) {
                final inset = _sideInset(context, box.maxWidth);
                return ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(inset, 4, inset,
                      24 + MediaQuery.paddingOf(context).bottom),
                  itemCount: noteAt + (hidden > 0 ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i < groups.length) {
                      return _AnimeSection(group: groups[i]);
                    }
                    if (i < noteAt) return const MangaDownloadsSection();
                    return Padding(
                      padding: const EdgeInsets.only(top: KiroTokens.gutterMd),
                      child: AdultHiddenNote(count: hidden),
                    );
                  },
                );
              });
            }),
          ),
        ],
      ),
    ));
  }
}

/// The Offline mode switch (see [OfflineModeRow]), lined up with the list.
class _OfflineModeSwitch extends StatelessWidget {
  const _OfflineModeSwitch();

  @override
  Widget build(BuildContext context) {
    if (OfflineModeService.maybe == null) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final inset = _sideInset(context, box.maxWidth);
      return Padding(
        padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
        child: const KiroListGroup(children: [OfflineModeRow()]),
      );
    });
  }
}

class _SearchBar extends StatefulWidget {
  const _SearchBar();

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  final _text = TextEditingController();
  final controller = Get.find<DownloadsController>();

  @override
  void initState() {
    super.initState();
    _text.text = controller.query.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only useful once there's something to search.
    return Obx(() {
      if (controller.downloads.shownItems.isEmpty) {
        return const SizedBox.shrink();
      }
      return LayoutBuilder(builder: (context, box) {
        final inset = _sideInset(context, box.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
          child: KiroSearchField(
            controller: _text,
            hint: 'Search downloads…',
            onChanged: (v) => controller.query.value = v,
          ),
        );
      });
    });
  }
}

class _FilterChips extends GetView<DownloadsController> {
  const _FilterChips();

  static const _labels = {
    DownloadFilter.all: 'All',
    DownloadFilter.ready: 'Ready',
    DownloadFilter.active: 'In progress',
    DownloadFilter.failed: 'Failed',
  };

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (controller.downloads.shownItems.isEmpty) {
        return const SizedBox.shrink();
      }
      final current = controller.filter.value;
      return SizedBox(
        height: 44,
        child: LayoutBuilder(
          builder: (context, box) => ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
                horizontal: _sideInset(context, box.maxWidth)),
            children: [
              for (final f in DownloadFilter.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: KiroPill(
                    label: _labels[f]!,
                    selected: f == current,
                    onTap: () => controller.filter.value = f,
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }
}

Widget _posterBox(String url, {Map<String, String>? headers, IconData? icon}) {
  Widget fallback() => Container(
        color: KiroTokens.surfaceContainer,
        child: icon == null
            ? null
            : Icon(icon, color: KiroTokens.outline, size: 20),
      );
  return ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox(
      width: 40,
      height: 56,
      child: url.isEmpty
          ? fallback()
          : CachedNetworkImage(
              imageUrl: url,
              httpHeaders: headers,
              fit: BoxFit.cover,
              memCacheWidth: 120,
              errorWidget: (_, __, ___) => fallback(),
            ),
    ),
  );
}

class _AnimeSection extends GetView<DownloadsController> {
  final AnimeDownloadGroup group;
  const _AnimeSection({required this.group});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final collapsed = controller.isCollapsed(group.detailUrl);
      final n = group.items.length;
      final count = '$n ${n == 1 ? 'episode' : 'episodes'}'
          '${group.totalBytes > 0 ? ' · ${DownloadsController.formatBytes(group.totalBytes)}' : ''}';
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Anime header: tap to collapse/expand.
            InkWell(
              onTap: () => controller.toggleCollapsed(group.detailUrl),
              child: Row(
                children: [
                  _posterBox(group.posterUrl),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(group.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KiroText.sectionTitle),
                          const SizedBox(height: 2),
                          Text(count,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: kKiroCaption),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_sweep_outlined,
                        color: KiroTokens.onSurfaceVariant, size: 20),
                    tooltip: 'Delete all',
                    onPressed: () => controller.confirmDeleteGroup(group),
                  ),
                  Icon(
                    collapsed ? Icons.expand_more : Icons.expand_less,
                    color: KiroTokens.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            if (!collapsed)
              KiroListGroup(
                children: [
                  for (final item in group.items) _EpisodeRow(item: item)
                ],
              ),
          ],
        ),
      );
    });
  }
}

class _EpisodeRow extends GetView<DownloadsController> {
  final DownloadItem item;
  const _EpisodeRow({required this.item});

  bool get _active =>
      item.status == DownloadStatus.fetching ||
      item.status == DownloadStatus.downloading;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('dismiss_${item.key}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: _danger.withValues(alpha: 0.15),
        child: const Icon(Icons.delete_outline, color: _danger),
      ),
      confirmDismiss: (_) async {
        controller.confirmDelete(item);
        return false;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => controller.open(item),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                child: Row(
                  children: [
                    _LeadingIcon(item: item),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _episodeLabel(item),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KiroText.titleMd,
                          ),
                          const SizedBox(height: 2),
                          _StatusLine(item: item),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: KiroTokens.outline, size: 20),
                      onPressed: () => controller.confirmDelete(item),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_active)
            Obx(() {
              final p = controller.downloads.progress[item.key] ?? 0.0;
              return LinearProgressIndicator(
                value: p > 0 ? p : null,
                minHeight: 2,
                backgroundColor: KiroTokens.outlineVariant,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(KiroTokens.primary),
              );
            }),
        ],
      ),
    );
  }

  static String _episodeLabel(DownloadItem i) {
    final se = i.season != null && i.episodeNumber != null
        ? 'S${i.season} · E${i.episodeNumber}'
        : (i.episodeNumber != null ? 'E${i.episodeNumber}' : '');
    final title = i.episodeTitle.trim();
    if (se.isEmpty) return title.isEmpty ? 'Episode' : title;
    return title.isEmpty ? se : '$se · $title';
  }
}

class _LeadingIcon extends StatelessWidget {
  final DownloadItem item;
  const _LeadingIcon({required this.item});

  @override
  Widget build(BuildContext context) {
    IconData icon;
    Color color = KiroTokens.onSurfaceVariant;
    switch (item.status) {
      case DownloadStatus.done:
        icon = Icons.play_circle_fill;
      case DownloadStatus.failed:
        icon = Icons.refresh_rounded;
        color = _danger;
      case DownloadStatus.paused:
        icon = Icons.play_arrow_rounded;
      case DownloadStatus.queued:
      case DownloadStatus.fetching:
      case DownloadStatus.downloading:
        icon = Icons.downloading_rounded;
    }
    return Icon(icon, color: color, size: 26);
  }
}

class _StatusLine extends GetView<DownloadsController> {
  final DownloadItem item;
  const _StatusLine({required this.item});

  static const _muted = kKiroRowSubtitle;

  @override
  Widget build(BuildContext context) {
    final meta = [
      item.resolution,
      if (item.audioName.isNotEmpty) item.audioName,
    ].where((s) => s.isNotEmpty).join(' · ');

    switch (item.status) {
      case DownloadStatus.done:
        return Text(
          '$meta${item.totalBytes > 0 ? ' · ${DownloadsController.formatBytes(item.totalBytes)}' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _muted,
        );
      case DownloadStatus.failed:
        return Text(
          '${item.failReason ?? 'Failed'} · tap to retry',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _muted.copyWith(color: _danger),
        );
      case DownloadStatus.paused:
        return const Text('Paused · tap to resume', style: _muted);
      case DownloadStatus.queued:
        return const Text('Queued', style: _muted);
      case DownloadStatus.fetching:
      case DownloadStatus.downloading:
        return Obx(() {
          final p = controller.downloads.progress[item.key] ?? 0.0;
          return Text(
            item.status == DownloadStatus.fetching
                ? 'Preparing…'
                : '${(p * 100).toStringAsFixed(0)}%',
            style: _muted,
          );
        });
    }
  }
}

// ---- manga -------------------------------------------------------------------

/// Downloaded manga titles, without the ones the 18+ lock hides; empty when
/// the manga downloader isn't running. Reactive inside an `Obx`.
List<MangaDlTitle> mangaDownloadTitles() => Get.isRegistered<MangaDownloads>()
    ? Get.find<MangaDownloads>().shownTitles()
    : const [];

/// The Downloads page's "Manga" section: one row per downloaded title,
/// opening that title's chapters (`MANGA_DOWNLOADS`).
class MangaDownloadsSection extends StatelessWidget {
  const MangaDownloadsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final titles = mangaDownloadTitles();
      if (titles.isEmpty) return const SizedBox.shrink();
      return Column(
        key: const ValueKey('downloads-manga-section'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'Manga'),
          for (final t in titles) _MangaTitleRow(title: t),
        ],
      );
    });
  }
}

class _MangaTitleRow extends StatelessWidget {
  final MangaDlTitle title;
  const _MangaTitleRow({required this.title});

  @override
  Widget build(BuildContext context) {
    final t = title;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KiroSurfaceCard(
        padding: const EdgeInsets.all(12),
        onTap: () => Get.toNamed(Routes.MANGA_DOWNLOADS, arguments: t.slug),
        child: Row(
          children: [
            _posterBox(t.thumbnail,
                headers: t.thumbnail.isEmpty
                    ? null
                    : ImageHeaders.forUrl(t.thumbnail),
                icon: Icons.menu_book_rounded),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.titleMd),
                  const SizedBox(height: 2),
                  Text(mangaDlSummary(t),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kKiroRowSubtitle),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                size: 22, color: KiroTokens.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
