/// Identity and state of one offline episode download.
///
/// Pure Dart — no Flutter imports — so everything here is unit-testable
/// (see test/download_item_test.dart). Persisted twice: in the GetStorage
/// index (`downloads_v1`) for instant load, and as `item.json` inside the
/// download's own directory, which is the authoritative copy the index is
/// reconciled against on startup.
library;

enum DownloadStatus { queued, fetching, downloading, paused, failed, done }

/// The path of an episode link, whether it arrives as a bare path
/// (`/episode/x/`) or a full URL (`https://host/episode/x/`). The backend
/// gives either depending on how the link was cached.
String _episodePath(String episodeLink) {
  final trimmed = episodeLink.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.host.isNotEmpty && uri.path.isNotEmpty) {
    return uri.path;
  }
  return trimmed;
}

/// `/episode/<slug>-<season>x<ep>/` → slug key usable as a directory name.
///
/// Falls back to a stable hex of the raw link so an unparseable path still
/// downloads — the key just isn't pretty.
String downloadKeyFromEpisodeLink(String episodeLink) {
  var path = _episodePath(episodeLink);
  // Links can arrive percent-encoded ("k%20on!!"); decode so the encoding
  // bytes don't leak digits into the slug.
  try {
    path = Uri.decodeComponent(path);
  } on ArgumentError {
    // Malformed escape — slug the raw text instead.
  }
  final m = RegExp(r'^/episode/([^/]+)/?$').firstMatch(path);
  if (m != null) path = m.group(1)!;
  final slug = path
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9-]+'), '-')
      .replaceAll(RegExp(r'-{2,}'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isNotEmpty) return slug;
  return 'dl-${episodeLink.hashCode.toUnsigned(32).toRadixString(16)}';
}

class SeasonEpisode {
  final int season;
  final int episode;
  const SeasonEpisode(this.season, this.episode);
}

/// Same shape the comment service parses (`^/episode/.+-(\d+)x(\d+)/?$`),
/// duplicated here so the offline stack has no dependency on it.
SeasonEpisode? seasonEpisodeFromPath(String episodeLink) {
  final m = RegExp(r'^/episode/.+-(\d+)x(\d+)/?$')
      .firstMatch(_episodePath(episodeLink));
  if (m == null) return null;
  final season = int.tryParse(m.group(1)!);
  final episode = int.tryParse(m.group(2)!);
  if (season == null || episode == null) return null;
  return SeasonEpisode(season, episode);
}

class DownloadItem {
  final String key;
  final String animeTitle;
  final String animeDetailUrl;
  final String posterUrl;
  final String episodeTitle;
  final String episodeLink;
  final int? season;
  final int? episodeNumber;
  final String resolution;
  final String audioName;
  final String audioLang;
  final int totalBytes;
  final int videoSegmentCount;
  final int audioSegmentCount;
  final DownloadStatus status;
  final DateTime createdAt;
  final String? failReason;

  /// The title was known to be 18+ when this download was started. Kept
  /// with the download because the files outlive everything else the app
  /// knows about the title, and offline there is nobody to ask.
  final bool isAdult;

  /// Whether [isAdult] is an answer. False only for a download read back
  /// from a file saved before the flag existed: nobody has said yet whether
  /// its title is 18+, and `false` there means "not asked". Such an item is
  /// written back without the flag, so it stays unanswered until the title's
  /// details have been asked and [copyWith] is handed the answer.
  final bool adultKnown;

  const DownloadItem({
    required this.key,
    required this.animeTitle,
    required this.animeDetailUrl,
    required this.posterUrl,
    required this.episodeTitle,
    required this.episodeLink,
    required this.season,
    required this.episodeNumber,
    required this.resolution,
    required this.audioName,
    required this.audioLang,
    required this.totalBytes,
    required this.videoSegmentCount,
    required this.audioSegmentCount,
    required this.status,
    required this.createdAt,
    this.failReason,
    this.isAdult = false,
    this.adultKnown = true,
  });

  /// [resolution] is written back by a run that had to take another rung
  /// than the one picked: the row describes the file on disk. Handing
  /// [isAdult] is an answer: the copy is [adultKnown].
  DownloadItem copyWith({
    DownloadStatus? status,
    int? totalBytes,
    int? videoSegmentCount,
    int? audioSegmentCount,
    String? failReason,
    bool clearFailReason = false,
    String? resolution,
    bool? isAdult,
  }) {
    return DownloadItem(
      key: key,
      animeTitle: animeTitle,
      animeDetailUrl: animeDetailUrl,
      posterUrl: posterUrl,
      episodeTitle: episodeTitle,
      episodeLink: episodeLink,
      season: season,
      episodeNumber: episodeNumber,
      resolution: resolution ?? this.resolution,
      audioName: audioName,
      audioLang: audioLang,
      totalBytes: totalBytes ?? this.totalBytes,
      videoSegmentCount: videoSegmentCount ?? this.videoSegmentCount,
      audioSegmentCount: audioSegmentCount ?? this.audioSegmentCount,
      status: status ?? this.status,
      createdAt: createdAt,
      failReason: clearFailReason ? null : (failReason ?? this.failReason),
      isAdult: isAdult ?? this.isAdult,
      adultKnown: isAdult != null || adultKnown,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'animeTitle': animeTitle,
        'animeDetailUrl': animeDetailUrl,
        'posterUrl': posterUrl,
        'episodeTitle': episodeTitle,
        'episodeLink': episodeLink,
        'season': season,
        'episodeNumber': episodeNumber,
        'resolution': resolution,
        'audioName': audioName,
        'audioLang': audioLang,
        'totalBytes': totalBytes,
        'videoSegmentCount': videoSegmentCount,
        'audioSegmentCount': audioSegmentCount,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'failReason': failReason,
        if (adultKnown) 'isAdult': isAdult,
      };

  factory DownloadItem.fromJson(Map<String, dynamic> json) {
    return DownloadItem(
      key: json['key'] as String? ?? '',
      animeTitle: json['animeTitle'] as String? ?? '',
      animeDetailUrl: json['animeDetailUrl'] as String? ?? '',
      posterUrl: json['posterUrl'] as String? ?? '',
      episodeTitle: json['episodeTitle'] as String? ?? '',
      episodeLink: json['episodeLink'] as String? ?? '',
      season: json['season'] as int?,
      episodeNumber: json['episodeNumber'] as int?,
      resolution: json['resolution'] as String? ?? '',
      audioName: json['audioName'] as String? ?? '',
      audioLang: json['audioLang'] as String? ?? '',
      totalBytes: json['totalBytes'] as int? ?? 0,
      videoSegmentCount: json['videoSegmentCount'] as int? ?? 0,
      audioSegmentCount: json['audioSegmentCount'] as int? ?? 0,
      // Unknown status (older/newer app version): paused is the safe state —
      // resumable, no work scheduled.
      status: DownloadStatus.values.asNameMap()[json['status']] ??
          DownloadStatus.paused,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      failReason: json['failReason'] as String?,
      isAdult: _adultFlag(json['isAdult']),
      adultKnown: json['isAdult'] != null,
    );
  }
}

/// A stored 18+ flag: true, 1, "true" or "1" are adult; anything else, a
/// download saved before the flag existed included, is not.
bool _adultFlag(Object? raw) => switch (raw) {
      bool b => b,
      num n => n == 1,
      String s => const {'true', '1'}.contains(s.trim().toLowerCase()),
      _ => false,
    };
