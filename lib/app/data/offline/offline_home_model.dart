/// What the offline home shows, worked out from the downloads alone.
///
/// Plain Dart: the anime downloads, the saved manga and a few look-ups in, the
/// screen's content out -- so the series cards, their badges, the episode
/// lines, the counts and the filter/search rules are tested without a device
/// (test/offline_home_model_test.dart).
library;

import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart'
    show catalogueIdOf;
import 'package:suraj_anime/app/data/sources/catalogue_source.dart'
    show CatalogueId;
import 'package:suraj_anime/app/model/download_item.dart';

/// Where the viewer stopped in a downloaded episode, as `DownloadService`
/// stores it. Null when never started, or watched to the end (the service
/// clears the spot then).
typedef WatchSpot = ({int position, int duration});
typedef WatchSpotOf = WatchSpot? Function(String key);

/// Whether a download's episode has been played to the end
/// (`DownloadService.watchedToEnd`). Not the watch history, which records
/// every episode that was opened.
typedef WatchedOf = bool Function(DownloadItem item);

/// The filter chips: All, Anime, Manga.
enum OfflineFilter { all, anime, manga }

/// The small badge beside a series title.
enum OfflineBadge { sub, dub, hindi }

extension OfflineBadgeLabel on OfflineBadge {
  String get label => switch (this) {
        OfflineBadge.sub => 'SUB',
        OfflineBadge.dub => 'DUB',
        OfflineBadge.hindi => 'HINDI',
      };
}

/// Sub or Dub for a download of the Sub/Dub catalogue (its audio name is the
/// server group, `Sub` or `Dub`); Hindi for everything else.
OfflineBadge badgeOf(DownloadItem i) {
  if (catalogueIdOf(i.animeDetailUrl) != CatalogueId.anikoto) {
    return OfflineBadge.hindi;
  }
  return i.audioName.trim().toLowerCase() == 'dub'
      ? OfflineBadge.dub
      : OfflineBadge.sub;
}

/// One downloaded episode row.
class OfflineEpisode {
  final DownloadItem item;

  /// "Ep 12 · Arise from the Shadow".
  final String title;

  /// "14m left · 420 MB", "Watched · 410 MB", "Paused", …
  final String status;

  /// The row plays now (the download is finished).
  final bool playable;

  /// Played to the end: its play box is the quiet one.
  final bool watched;

  const OfflineEpisode({
    required this.item,
    required this.title,
    required this.status,
    required this.playable,
    required this.watched,
  });
}

/// One anime in one language: the card with its episodes.
class OfflineSeries {
  /// Stable across rebuilds: the anime and its badge.
  final String id;
  final String title;
  final String posterUrl;
  final OfflineBadge badge;
  final List<OfflineEpisode> episodes;
  final int bytes;
  final DateTime latest;

  const OfflineSeries({
    required this.id,
    required this.title,
    required this.posterUrl,
    required this.badge,
    required this.episodes,
    required this.bytes,
    required this.latest,
  });

  /// "2 episodes · 830 MB".
  String get subtitle {
    final n = episodes.length;
    final count = '$n ${n == 1 ? 'episode' : 'episodes'}';
    return bytes > 0 ? '$count · ${offlineBytes(bytes)}' : count;
  }
}

/// One saved manga title.
class OfflineManga {
  final MangaDlTitle title;

  /// "Ch. 112–118".
  final String chapters;

  /// "28 MB".
  final String size;

  const OfflineManga({
    required this.title,
    required this.chapters,
    required this.size,
  });

  String get slug => title.slug;
  String get name => title.title;
  String get thumbnail => title.thumbnail;
}

class OfflineHomeModel {
  /// After the search, before the filter: the filter only hides sections.
  final List<OfflineSeries> series;
  final List<OfflineManga> manga;

  /// Everything on the device, whatever the search: "1.26 GB used".
  final int animeBytes;
  final int mangaBytes;

  /// Downloads of any kind before the search -- tells "nothing downloaded"
  /// from "nothing matches".
  final bool hasAnything;

  const OfflineHomeModel({
    required this.series,
    required this.manga,
    required this.animeBytes,
    required this.mangaBytes,
    required this.hasAnything,
  });

  int get totalBytes => animeBytes + mangaBytes;

  int get episodeCount => series.fold(0, (s, e) => s + e.episodes.length);

  /// "3 SERIES · 5 EPS".
  String get animeCountLabel {
    final n = series.length;
    final e = episodeCount;
    return '$n SERIES · $e ${e == 1 ? 'EP' : 'EPS'}';
  }

  /// "2 SERIES".
  String get mangaCountLabel => '${manga.length} SERIES';

  /// "1.26 GB used".
  String get usedLabel => '${offlineBytes(totalBytes)} used';

  bool showsAnime(OfflineFilter f) => f != OfflineFilter.manga;
  bool showsManga(OfflineFilter f) => f != OfflineFilter.anime;
}

/// Builds the offline home.
///
/// * Series: one card per anime AND language, so a title saved in both Sub
///   and Dub is two cards, each with its own badge. Newest first; episodes
///   latest first (by season, then episode).
/// * Manga: titles with at least one chapter saved -- only those open
///   without the internet. By title.
/// * [query] matches anime titles, episode titles and manga titles.
/// * [storedItems] and [storedManga] are everything on the device, when
///   [items] and [manga] leave out what the 18+ lock hides: the storage
///   figures count them, since they take the room either way.
OfflineHomeModel buildOfflineHome({
  required List<DownloadItem> items,
  required List<MangaDlTitle> manga,
  required WatchSpotOf spotOf,
  required WatchedOf watchedOf,
  String query = '',
  List<DownloadItem>? storedItems,
  List<MangaDlTitle>? storedManga,
}) {
  final byBadge = <OfflineBadge, List<DownloadItem>>{};
  for (final i in items) {
    (byBadge[badgeOf(i)] ??= []).add(i);
  }
  final series = <OfflineSeries>[];
  for (final entry in byBadge.entries) {
    for (final g in groupDownloads(entry.value, query: query)) {
      series.add(_seriesOf(g, entry.key, spotOf, watchedOf));
    }
  }
  series.sort((a, b) => b.latest.compareTo(a.latest));

  final q = query.trim().toLowerCase();
  final savedManga = [
    for (final t in manga)
      if (t.saved > 0 && (q.isEmpty || t.title.toLowerCase().contains(q)))
        OfflineManga(
          title: t,
          chapters: mangaChapterRange(t),
          size: offlineBytes(_savedBytes(t)),
        ),
  ];

  return OfflineHomeModel(
    series: series,
    manga: savedManga,
    animeBytes: (storedItems ?? items).fold(0, (s, i) => s + i.totalBytes),
    mangaBytes: (storedManga ?? manga).fold(0, (s, t) => s + _savedBytes(t)),
    hasAnything: items.isNotEmpty || manga.any((t) => t.saved > 0),
  );
}

int _savedBytes(MangaDlTitle t) => t.chapters
    .where((c) => c.state.isDone)
    .fold(0, (s, c) => s + c.bytes);

OfflineSeries _seriesOf(AnimeDownloadGroup g, OfflineBadge badge,
    WatchSpotOf spotOf, WatchedOf watchedOf) {
  return OfflineSeries(
    id: '${g.detailUrl}#${badge.name}',
    title: g.title,
    posterUrl: g.posterUrl,
    badge: badge,
    // Latest episode on top, as the mock lists them (Ep 12, then Ep 11).
    episodes: [
      for (final i in g.items.reversed) _episodeOf(i, spotOf, watchedOf)
    ],
    bytes: g.totalBytes,
    latest: g.latest,
  );
}

OfflineEpisode _episodeOf(
    DownloadItem i, WatchSpotOf spotOf, WatchedOf watchedOf) {
  final size = i.totalBytes > 0 ? offlineBytes(i.totalBytes) : '';
  String withSize(String s) => size.isEmpty ? s : '$s · $size';
  switch (i.status) {
    case DownloadStatus.done:
      final spot = spotOf(i.key);
      if (spot != null && spot.duration > 0 && spot.position > 0) {
        final left = Duration(
            milliseconds:
                (spot.duration - spot.position).clamp(0, spot.duration));
        return OfflineEpisode(
          item: i,
          title: offlineEpisodeTitle(i),
          status: withSize(minutesLeftLabel(left)),
          playable: true,
          watched: false,
        );
      }
      final watched = watchedOf(i);
      return OfflineEpisode(
        item: i,
        title: offlineEpisodeTitle(i),
        status: watched
            ? withSize('Watched')
            : (i.resolution.trim().isEmpty
                ? (size.isEmpty ? 'Ready' : size)
                : withSize(i.resolution.trim())),
        playable: true,
        watched: watched,
      );
    case DownloadStatus.paused:
      return _unfinished(i, 'Paused · needs internet to finish');
    case DownloadStatus.failed:
      return _unfinished(i, 'Not finished · needs internet');
    case DownloadStatus.queued:
      return _unfinished(i, 'Queued');
    case DownloadStatus.fetching:
    case DownloadStatus.downloading:
      return _unfinished(i, 'Downloading');
  }
}

OfflineEpisode _unfinished(DownloadItem i, String status) => OfflineEpisode(
      item: i,
      title: offlineEpisodeTitle(i),
      status: status,
      playable: false,
      watched: false,
    );

/// "Ep 12 · Arise from the Shadow"; "S2 Ep 07 · …" past the first season.
/// An episode title that only repeats the number ("Episode 12") is left
/// out.
String offlineEpisodeTitle(DownloadItem i) {
  final n = i.episodeNumber;
  final ep = n == null ? null : 'Ep ${n.toString().padLeft(2, '0')}';
  final head = ep == null
      ? null
      : (i.season != null && i.season! > 1 ? 'S${i.season} $ep' : ep);
  var name = i.episodeTitle.trim();
  if (RegExp(r'^(episode|ep\.?)\s*\d+$', caseSensitive: false)
      .hasMatch(name)) {
    name = '';
  }
  if (head == null) return name.isEmpty ? 'Episode' : name;
  return name.isEmpty ? head : '$head · $name';
}

/// "14m left", "1h 5m left"; under a minute is "1m left".
String minutesLeftLabel(Duration d) {
  var minutes = (d.inSeconds / 60).ceil();
  if (minutes < 1) minutes = 1;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m left';
  return m == 0 ? '${h}h left' : '${h}h ${m}m left';
}

/// "830 MB", "4.2 MB", "1.26 GB", "640 KB".
String offlineBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
  if (bytes >= mb) {
    final v = bytes / mb;
    return '${v.toStringAsFixed(v >= 10 ? 0 : 1)} MB';
  }
  return '${(bytes / kb).ceil()} KB';
}

/// "Ch. 112–118" over a title's saved chapters, "Ch. 84" for one,
/// "3 chapters" when they carry no numbers.
String mangaChapterRange(MangaDlTitle t) {
  final done = t.chapters.where((c) => c.state.isDone).toList();
  final numbers = [
    for (final c in done)
      if (c.number != null) c.number!,
  ]..sort();
  if (numbers.isEmpty) {
    return '${done.length} ${done.length == 1 ? 'chapter' : 'chapters'}';
  }
  String fmt(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  final lo = numbers.first;
  final hi = numbers.last;
  return lo == hi ? 'Ch. ${fmt(lo)}' : 'Ch. ${fmt(lo)}–${fmt(hi)}';
}

/// Which saved chapter a manga tile opens: where the reader last stopped,
/// when that chapter is saved; else the last chapter opened, when saved;
/// else the first saved one. Null when nothing is saved.
({String chapterId, String chapterTitle, int? page})? mangaOpenTarget(
  MangaDlTitle t, {
  String? positionChapterId,
  int? positionPage,
  String? lastChapterId,
}) {
  final done = t.chapters.where((c) => c.state.isDone).toList();
  if (done.isEmpty) return null;
  MangaDlChapter? byId(String? id) =>
      id == null ? null : done.where((c) => c.id == id).firstOrNull;
  final atPosition = byId(positionChapterId);
  if (atPosition != null) {
    return (
      chapterId: atPosition.id,
      chapterTitle: atPosition.title,
      page: positionPage
    );
  }
  final last = byId(lastChapterId) ?? done.first;
  return (chapterId: last.id, chapterTitle: last.title, page: null);
}
