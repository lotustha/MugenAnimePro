import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The progress bar only: the accent is never the play button's fill.
const _accent = AppColors.brand;

/// Home "Downloads" section: one card per ANIME (not per episode), each showing
/// how many episodes are saved and overall watch progress, plus a header
/// button to the full Downloads page. Hidden when empty.
class DownloadsHomeSection extends StatelessWidget {
  const DownloadsHomeSection({super.key});

  @override
  Widget build(BuildContext context) {
    final downloads = Get.find<DownloadService>();
    return Obx(() {
      // Track items, active-download progress, and watch-position changes.
      downloads.watchProgressRev.value;
      downloads.progress.length;
      // Without the titles the 18+ lock hides: the shelf goes with them.
      final shown = downloads.shownItems;
      if (shown.isEmpty) return const SizedBox.shrink();
      final groups = groupDownloads(shown);
      if (groups.isEmpty) return const SizedBox.shrink();
      // The tablet gutter on a tablet; a phone keeps 16 however it is held.
      final pad = context.isTabletUi ? kPageGutterTablet : kPageGutter;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 6, left: pad, right: pad - 12),
            child: SectionHeader(
              title: 'Downloads',
              onSeeAll: () => Get.toNamed(Routes.DOWNLOADS),
            ),
          ),
          SizedBox(
            height: 152,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: groups.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) =>
                  _AnimeDownloadCard(group: groups[i], downloads: downloads),
            ),
          ),
        ],
      );
    });
  }
}

class _AnimeDownloadCard extends StatelessWidget {
  final AnimeDownloadGroup group;
  final DownloadService downloads;
  const _AnimeDownloadCard({required this.group, required this.downloads});

  @override
  Widget build(BuildContext context) {
    final count = group.items.length;
    final active = group.items.firstWhereOrNull((i) =>
        i.status == DownloadStatus.downloading ||
        i.status == DownloadStatus.fetching ||
        i.status == DownloadStatus.queued);

    // Progress bar: an active download's progress, else average watch progress
    // across finished episodes (so it doubles as continue-watching per series).
    double? bar;
    Color barColor = _accent;
    if (active != null) {
      final p = downloads.progress[active.key] ?? 0.0;
      bar = p > 0 ? p : null;
    } else {
      final done =
          group.items.where((i) => i.status == DownloadStatus.done).toList();
      if (done.isNotEmpty) {
        final sum =
            done.fold<double>(0, (s, i) => s + downloads.watchFraction(i.key));
        final avg = sum / done.length;
        bar = avg > 0 ? avg : null;
      }
    }

    return SizedBox(
      width: 132,
      child: GestureDetector(
        onTap: () => Get.toNamed(Routes.DOWNLOADS),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                children: [
                  SizedBox(
                    width: 132,
                    height: 96,
                    child: group.posterUrl.isEmpty
                        ? Container(color: AppColors.surface)
                        : CachedNetworkImage(
                            imageUrl: group.posterUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 300,
                            errorWidget: (_, __, ___) =>
                                Container(color: AppColors.surface),
                          ),
                  ),
                  // Everything below is drawn over the poster: black scrims
                  // and white on them, not surface and text tokens.
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.55),
                          ],
                          stops: const [0.5, 1.0],
                        ),
                      ),
                    ),
                  ),
                  // Episode-count badge.
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('$count ${count == 1 ? 'ep' : 'eps'}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: active != null
                            ? Colors.black.withValues(alpha: 0.55)
                            : AppColors.action,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        active != null
                            ? Icons.downloading_rounded
                            : Icons.play_arrow_rounded,
                        color:
                            active != null ? Colors.white : AppColors.onAction,
                        size: 20,
                      ),
                    ),
                  ),
                  if (bar != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: bar,
                        minHeight: 3,
                        backgroundColor: Colors.white.withValues(alpha: 0.15),
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(group.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600)),
            Text(
              active != null
                  ? 'Downloading'
                  : '$count ${count == 1 ? 'episode' : 'episodes'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
