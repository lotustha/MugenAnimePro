/// Reconciles the fast GetStorage downloads index against what is actually
/// on disk. Pure Dart — the service feeds it and persists the result.
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/download_item.dart';

/// Disk wins: the `item.json` files inside `downloads/<key>/` are the
/// authoritative record (they survive `LocalStorageService.eraseAll()`,
/// which wipes the whole GetStorage box). Whatever the GetStorage index
/// remembered is discarded wholesale and rebuilt from this scan — an entry
/// without a directory is gone, a directory without an entry comes back.
///
/// In-flight statuses (queued/fetching/downloading) mean the app died
/// mid-download — normalize them to paused so nothing looks active that
/// isn't, and the user gets a Resume button.
List<DownloadItem> normalizeDiskIndex(List<DownloadItem> onDisk) {
  final out = <DownloadItem>[];
  for (final item in onDisk) {
    switch (item.status) {
      case DownloadStatus.queued:
      case DownloadStatus.fetching:
      case DownloadStatus.downloading:
        out.add(item.copyWith(status: DownloadStatus.paused));
      case DownloadStatus.paused:
      case DownloadStatus.failed:
      case DownloadStatus.done:
        out.add(item);
    }
  }
  out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return out;
}

/// The next episode to auto-play after [current]: the `done` download of the
/// SAME anime with the smallest (season, episode) strictly greater than the
/// current one. Null when [current] is the last downloaded episode. Pure.
DownloadItem? nextDownloadedAfterIn(
    DownloadItem current, List<DownloadItem> all) {
  int rank(DownloadItem i) => (i.season ?? 0) * 100000 + (i.episodeNumber ?? 0);
  final curRank = rank(current);
  DownloadItem? best;
  for (final i in all) {
    if (i.status != DownloadStatus.done) continue;
    if (i.animeDetailUrl != current.animeDetailUrl) continue;
    if (i.key == current.key) continue;
    if (rank(i) <= curRank) continue;
    if (best == null || rank(i) < rank(best)) best = i;
  }
  return best;
}

/// Downloads screen filter tabs.
enum DownloadFilter { all, ready, active, failed }

/// One anime's downloads, grouped for the Downloads screen.
class AnimeDownloadGroup {
  final String title;
  final String detailUrl;
  final String posterUrl;
  final List<DownloadItem> items; // sorted by season, then episode
  final int totalBytes;
  final DateTime latest; // newest createdAt in the group, for group ordering
  const AnimeDownloadGroup({
    required this.title,
    required this.detailUrl,
    required this.posterUrl,
    required this.items,
    required this.totalBytes,
    required this.latest,
  });
}

bool _matchesFilter(DownloadItem i, DownloadFilter f) {
  switch (f) {
    case DownloadFilter.all:
      return true;
    case DownloadFilter.ready:
      return i.status == DownloadStatus.done;
    case DownloadFilter.active:
      return i.status == DownloadStatus.queued ||
          i.status == DownloadStatus.fetching ||
          i.status == DownloadStatus.downloading ||
          i.status == DownloadStatus.paused;
    case DownloadFilter.failed:
      return i.status == DownloadStatus.failed;
  }
}

/// Groups downloads by anime for the Downloads screen, applying a text [query]
/// (matched against anime and episode title) and a status [filter]. Groups are
/// ordered newest-first; episodes within a group ascend by season then episode.
/// Pure so the grouping/sort/search is unit-testable.
List<AnimeDownloadGroup> groupDownloads(
  List<DownloadItem> items, {
  String query = '',
  DownloadFilter filter = DownloadFilter.all,
}) {
  final q = query.trim().toLowerCase();
  final byAnime = <String, List<DownloadItem>>{};
  for (final i in items) {
    if (!_matchesFilter(i, filter)) continue;
    if (q.isNotEmpty &&
        !i.animeTitle.toLowerCase().contains(q) &&
        !i.episodeTitle.toLowerCase().contains(q)) {
      continue;
    }
    (byAnime[i.animeDetailUrl.isNotEmpty ? i.animeDetailUrl : i.animeTitle] ??=
            [])
        .add(i);
  }

  int rank(DownloadItem i) => (i.season ?? 0) * 100000 + (i.episodeNumber ?? 0);
  final groups = <AnimeDownloadGroup>[];
  for (final entry in byAnime.entries) {
    final list = [...entry.value]..sort((a, b) => rank(a).compareTo(rank(b)));
    final latest =
        list.map((e) => e.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
    groups.add(AnimeDownloadGroup(
      title: list.first.animeTitle,
      detailUrl: list.first.animeDetailUrl,
      posterUrl: list
          .firstWhere((e) => e.posterUrl.isNotEmpty, orElse: () => list.first)
          .posterUrl,
      items: list,
      totalBytes: list.fold(0, (s, e) => s + e.totalBytes),
      latest: latest,
    ));
  }
  groups.sort((a, b) => b.latest.compareTo(a.latest));
  return groups;
}

/// User-facing reason for a failed download. The engine already retried and
/// re-signed before this is shown, so the copy states outcomes, not advice
/// to retry immediately.
String classifyFailure(Object e) {
  if (e is UnsupportedPlaylist) return "This episode can't be downloaded";
  if (e is FileSystemException) return 'Not enough storage';
  // A segment answered 200 with a web page: the host turned us away.
  if (e is NotVideoSegment) return 'The server refused this download';
  if (e is DioException) {
    if (e.response?.statusCode == 403)
      return 'The server refused this download';
    return 'Network error — check your connection';
  }
  return 'Download failed';
}
