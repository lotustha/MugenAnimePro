import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';

/// One row of the offline player's episode drawer: the catalog episode plus
/// whatever the download index knows about it (null = not on device, not
/// queued). Pure so the drawer's state is testable without the service.
class OfflineEpisodeRow {
  final Episode episode;
  final DownloadItem? download;
  const OfflineEpisodeRow({required this.episode, this.download});
}

/// Pairs [episodes] (catalog order preserved) with their download entries,
/// matching on the same key the downloader derives from the episode link —
/// the one identity both sides share.
List<OfflineEpisodeRow> offlineEpisodeRows(
    List<Episode> episodes, List<DownloadItem> items) {
  final byKey = {for (final i in items) i.key: i};
  return [
    for (final e in episodes)
      OfflineEpisodeRow(
        episode: e,
        download: e.episodeLink == null
            ? null
            : byKey[downloadKeyFromEpisodeLink(e.episodeLink!)],
      ),
  ];
}
