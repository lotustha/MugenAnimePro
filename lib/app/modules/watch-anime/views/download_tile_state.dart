import 'package:flutter/material.dart';
import 'package:suraj_anime/app/model/download_item.dart';

/// How the download tile's icon is coloured: white, faint, or danger.
enum DownloadTone { normal, muted, danger }

/// What the watch page's Download tile shows for the playing episode.
class DownloadTileState {
  final IconData icon;

  /// The state itself, short enough for a 12 px tile label.
  final String label;

  /// The longer explanation, shown under the action row only when it matters.
  final String? caption;

  /// 0..1 while downloading; null for an indeterminate ring.
  final double? progress;

  /// Draws the progress ring around the icon.
  final bool active;
  final DownloadTone tone;

  const DownloadTileState({
    required this.icon,
    required this.label,
    this.caption,
    this.progress,
    this.active = false,
    this.tone = DownloadTone.normal,
  });
}

/// The download lifecycle, in the same branch order the old download bar
/// used: preparing, done, in progress, paused, failed, not on this server,
/// then idle. Idle reads the same for everyone: what a free download costs
/// (one video) is said by the gate's confirmation, not by the tile.
DownloadTileState downloadTileState({
  required bool preparing,
  DownloadItem? item,
  double progress = 0,
  required bool downloadable,
}) {
  if (preparing) {
    return const DownloadTileState(
        icon: Icons.hourglass_top_rounded, label: 'Preparing', active: true);
  }
  switch (item?.status) {
    case DownloadStatus.done:
      return const DownloadTileState(
          icon: Icons.download_done_rounded, label: 'Saved');
    case DownloadStatus.downloading:
      return DownloadTileState(
        icon: Icons.downloading_rounded,
        label: '${(progress * 100).round()}%',
        progress: progress > 0 ? progress : null,
        active: true,
      );
    case DownloadStatus.fetching:
      return const DownloadTileState(
          icon: Icons.downloading_rounded, label: 'Preparing', active: true);
    case DownloadStatus.queued:
      return const DownloadTileState(
          icon: Icons.downloading_rounded, label: 'Queued', active: true);
    case DownloadStatus.paused:
      return const DownloadTileState(
          icon: Icons.download_rounded, label: 'Paused');
    case DownloadStatus.failed:
      return const DownloadTileState(
          icon: Icons.refresh_rounded,
          label: 'Retry',
          tone: DownloadTone.danger);
    case null:
      break;
  }
  if (!downloadable) {
    return const DownloadTileState(
      icon: Icons.file_download_off_rounded,
      label: 'Unavailable',
      caption: 'Download not available on this server',
      tone: DownloadTone.muted,
    );
  }
  return const DownloadTileState(
      icon: Icons.download_rounded, label: 'Download');
}
