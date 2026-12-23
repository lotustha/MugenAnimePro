import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/app_color.dart';

class DownloadsController extends GetxController {
  final DownloadService downloads = Get.find<DownloadService>();

  final query = ''.obs;
  final filter = DownloadFilter.all.obs;

  /// Anime detailUrls the user has collapsed in the list.
  final collapsed = <String>{}.obs;

  /// The downloads, grouped by anime, filtered by [query] and [filter].
  /// Reactive: reads `downloads.shownItems` (so a title hidden by the 18+
  /// lock is not listed), `query`, and `filter`.
  List<AnimeDownloadGroup> get groups => groupDownloads(
        downloads.shownItems,
        query: query.value,
        filter: filter.value,
      );

  bool isCollapsed(String detailUrl) => collapsed.contains(detailUrl);

  void toggleCollapsed(String detailUrl) {
    if (collapsed.contains(detailUrl)) {
      collapsed.remove(detailUrl);
    } else {
      collapsed.add(detailUrl);
    }
  }

  /// Test seam: where a finished download opens.
  @visibleForTesting
  void Function(DownloadItem item)? openPlayerOverride;

  /// Whether [item] may not be played or finished now: a download of an 18+
  /// title while 18+ mode is off. Says so, with the way to unlock (which
  /// then carries the tap out), and returns true.
  bool _refusedByAdultLock(DownloadItem item) {
    if (!downloadLocked(item)) return false;
    showAdultLockedNotice(onUnlocked: () => open(item));
    return true;
  }

  void open(DownloadItem item) {
    switch (item.status) {
      case DownloadStatus.done:
        if (_refusedByAdultLock(item)) return;
        final openPlayer = openPlayerOverride;
        if (openPlayer != null) return openPlayer(item);
        Get.toNamed(Routes.OFFLINE_PLAYER, arguments: item.key);
      case DownloadStatus.paused:
      case DownloadStatus.failed:
        if (_refusedByAdultLock(item)) return;
        // Resuming needs the network; with none, say so instead of queueing
        // a download that would only fail.
        if (OfflineModeService.noNetwork) {
          OfflineModeService.needsInternet(
              'Connect to the internet to finish this download.');
          return;
        }
        downloads.resume(item.key);
      case DownloadStatus.downloading:
      case DownloadStatus.fetching:
        downloads.pause(item.key);
      case DownloadStatus.queued:
        // Tapping a queued row does nothing; the queue reaches it on its own.
        break;
    }
  }

  void confirmDelete(DownloadItem item) =>
      confirmDeleteDownload(item, downloads: downloads);

  void confirmDeleteGroup(AnimeDownloadGroup group) {
    Get.defaultDialog(
      title: 'Delete all downloads?',
      middleText:
          'All ${group.items.length} downloaded ${group.items.length == 1 ? 'episode' : 'episodes'} '
          'of ${group.title} will be removed from this device.',
      backgroundColor: AppColors.surface,
      titleStyle: const TextStyle(color: AppColors.text),
      middleTextStyle: const TextStyle(color: AppColors.textMuted),
      radius: 12,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(Get.overlayContext!).pop(),
          child: const Text('Cancel',
              style: TextStyle(color: AppColors.textMuted)),
        ),
        ElevatedButton(
          // Destructive: the danger fill, with dark text because the danger
          // red is a light one.
          style: ElevatedButton.styleFrom(
            foregroundColor: AppColors.onAction,
            backgroundColor: AppColors.danger,
          ),
          onPressed: () async {
            Navigator.of(Get.overlayContext!).pop();
            for (final i in [...group.items]) {
              await downloads.delete(i.key);
            }
            AppNotice.show(
              title: 'Deleted',
              message: '${group.title} removed',
              icon: Icons.delete_outline_rounded,
            );
          },
          child: const Text('Delete all'),
        ),
      ],
    );
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(value >= 100 || unit == 0 ? 0 : 1)} '
        '${units[unit]}';
  }
}

/// The Downloads page's "Delete download?" dialog, for any screen that
/// removes one episode: the page itself and the offline home.
void confirmDeleteDownload(DownloadItem item, {DownloadService? downloads}) {
  Get.defaultDialog(
    title: 'Delete download?',
    middleText:
        '${item.animeTitle} — Episode ${item.episodeNumber ?? '?'} will be '
        'removed from this device.',
    backgroundColor: AppColors.surface,
    titleStyle: const TextStyle(color: AppColors.text),
    middleTextStyle: const TextStyle(color: AppColors.textMuted),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(Get.overlayContext!).pop(),
        child: const Text('Cancel',
            style: TextStyle(color: AppColors.textMuted)),
      ),
      ElevatedButton(
        // Destructive: the danger fill, with dark text because the danger
        // red is a light one.
        style: ElevatedButton.styleFrom(
          foregroundColor: AppColors.onAction,
          backgroundColor: AppColors.danger,
        ),
        onPressed: () async {
          Navigator.of(Get.overlayContext!).pop();
          await (downloads ?? Get.find<DownloadService>()).delete(item.key);
          AppNotice.show(
            title: 'Deleted',
            message: 'Download removed',
            icon: Icons.delete_outline_rounded,
          );
        },
        child: const Text('Delete'),
      ),
    ],
  );
}
