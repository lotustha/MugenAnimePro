class EpisodeInfo {
  final bool status;
  final String? episodeNumber;

  /// Referer the embed hosts expect, from the API (origin of the source site
  /// this episode was scraped from). play.zephyrix.top 403s without the
  /// matching one, so this beats any single global referer for episodes that
  /// came from the fallback source.
  final String? referer;

  /// Why there are no servers, when the backend knows.
  ///
  /// [hostsDown]: every server sat on a video host that was failing the
  /// backend's check when it looked -- usually back within minutes.
  /// [videoMissing]: the host answered, and it has no video for this episode
  /// (not uploaded yet, or taken down).
  /// Both stay false for a plain failure (API down, no signal) and for the
  /// anikoto catalogue, which never sends them. Without them the app said
  /// "check your connection" about a video that does not exist.
  final bool hostsDown;
  final bool videoMissing;

  /// Whether the catalogue's own API replied at all: any JSON object, or an
  /// error status. False when no reply came (no signal, a timeout) and when
  /// what came back was not ours (a captive portal's page).
  ///
  /// Not a field of the body: whoever made the request sets it
  /// (lib/app/data/episode_answer.dart). It only matters when there are no
  /// servers and no reason flag: an API that replied "nothing" is a problem
  /// on our side, and telling the viewer to check their connection sent them
  /// to fix the one thing that had just worked.
  final bool serverAnswered;
  final List<Server> subServers;
  final List<Server> dubServers;
  final List<Server> rawServers;

  /// Intro / outro seconds from the API (anikoto only; Hindi leaves null).
  final SkipRange? intro;
  final SkipRange? outro;

  EpisodeInfo({
    required this.status,
    this.episodeNumber,
    this.referer,
    this.hostsDown = false,
    this.videoMissing = false,
    this.serverAnswered = false,
    List<Server>? subServers,
    List<Server>? dubServers,
    List<Server>? rawServers,
    this.intro,
    this.outro,
  })  : subServers = subServers ?? [],
        dubServers = dubServers ?? [],
        rawServers = rawServers ?? [];

  /// An episode with no playable source. Returned instead of throwing when the
  /// API is down, rate-limited, or answers with an error body -- callers check
  /// [status] and show a message rather than dying on a cast.
  ///
  /// [serverAnswered]: see the field. Left false by the callers that never
  /// heard back.
  factory EpisodeInfo.unavailable({bool serverAnswered = false}) =>
      EpisodeInfo(status: false, serverAnswered: serverAnswered);

  /// Deliberately takes `dynamic`: the API answers `{"data": null}` on a miss,
  /// and it used to reach `fromJson` as a null Map and crash playback for real
  /// users (Crashlytics: "type 'Null' is not a subtype of type
  /// 'Map<String, dynamic>'"). Nothing in here may assume a field exists.
  factory EpisodeInfo.fromJson(dynamic json, {bool serverAnswered = false}) {
    if (json is! Map) {
      return EpisodeInfo.unavailable(serverAnswered: serverAnswered);
    }

    List<Server> servers(String key) {
      final raw = json[key];
      if (raw is! List) return [];
      return raw.map(Server.tryFromJson).whereType<Server>().toList();
    }

    return EpisodeInfo(
      status: json['status'] == true,
      episodeNumber: json['episodeNumber']?.toString(),
      referer: json['referer']?.toString(),
      hostsDown: json['hostsDown'] == true,
      videoMissing: json['videoMissing'] == true,
      serverAnswered: serverAnswered,
      subServers: servers('subServers'),
      dubServers: servers('dubServers'),
      rawServers: servers('rawServers'),
      intro: SkipRange.tryFromJson(json['intro']),
      outro: SkipRange.tryFromJson(json['outro']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'status': status,
      'episodeNumber': episodeNumber,
      'referer': referer,
      'hostsDown': hostsDown,
      'videoMissing': videoMissing,
      'subServers': subServers.map((e) => e.toJson()).toList(),
      'dubServers': dubServers.map((e) => e.toJson()).toList(),
      'rawServers': rawServers.map((e) => e.toJson()).toList(),
      'intro': intro?.toJson(),
      'outro': outro?.toJson(),
    };
  }
}

class Server {
  final String id;
  final String serverId;
  final String label;
  final String type;

  /// Direct streams, subtitles and the request headers they need, for the
  /// native player. Empty when the API gave none (Hindi, stored selections
  /// from before this field existed); the web player ignores them.
  final List<StreamSource> sources;
  final List<SubtitleTrack> subtitles;
  final Map<String, String> headers;

  Server({
    required this.id,
    required this.serverId,
    required this.label,
    required this.type,
    this.sources = const [],
    this.subtitles = const [],
    this.headers = const {},
  });

  /// Tolerant parse: missing fields become empty strings rather than throwing.
  /// Used where a Server is expected to exist (stored selection, anime detail).
  factory Server.fromJson(dynamic json) {
    final map = json is Map ? json : const {};
    return Server(
      id: map['id']?.toString() ?? '',
      serverId: map['serverId']?.toString() ?? '',
      label: map['label']?.toString() ?? '',
      type: map['type']?.toString() ?? '',
      sources: _list(map['sources'], StreamSource.tryFromJson),
      subtitles: _list(map['subtitles'], SubtitleTrack.tryFromJson),
      headers: stringMapOf(map['headers']),
    );
  }

  /// Returns null for anything that isn't a usable server entry, so one bad
  /// element in the list drops itself instead of taking the whole episode down.
  static Server? tryFromJson(dynamic json) {
    if (json is! Map) return null;
    final serverId = json['serverId']?.toString() ?? '';
    // serverId IS the embed URL for this backend. No URL, nothing to play.
    if (serverId.isEmpty) return null;
    return Server.fromJson(json);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'serverId': serverId,
      'label': label,
      'type': type,
      'sources': sources.map((e) => e.toJson()).toList(),
      'subtitles': subtitles.map((e) => e.toJson()).toList(),
      'headers': headers,
    };
  }
}

List<T> _list<T>(dynamic raw, T? Function(dynamic) parse) =>
    raw is List ? raw.map(parse).whereType<T>().toList() : <T>[];

/// A JSON object as `Map<String, String>`; anything else is empty.
Map<String, String> stringMapOf(dynamic raw) => raw is Map
    ? {
        for (final e in raw.entries)
          if (e.value != null) e.key.toString(): e.value.toString(),
      }
    : <String, String>{};

/// One direct stream of a server (`type` is `hls` for the anikoto API).
class StreamSource {
  final String file;
  final String type;

  const StreamSource({required this.file, required this.type});

  static StreamSource? tryFromJson(dynamic json) {
    if (json is! Map) return null;
    final file = json['file']?.toString() ?? '';
    if (file.isEmpty) return null;
    return StreamSource(file: file, type: json['type']?.toString() ?? '');
  }

  Map<String, dynamic> toJson() => {'file': file, 'type': type};
}

class SubtitleTrack {
  final String url;
  final String lang;

  const SubtitleTrack({required this.url, this.lang = ''});

  static SubtitleTrack? tryFromJson(dynamic json) {
    if (json is! Map) return null;
    final url = json['url']?.toString() ?? '';
    if (url.isEmpty) return null;
    return SubtitleTrack(url: url, lang: json['lang']?.toString() ?? '');
  }

  Map<String, dynamic> toJson() => {'url': url, 'lang': lang};
}

/// A `[start, end]` range in seconds (intro or outro).
class SkipRange {
  final int start;
  final int end;

  const SkipRange(this.start, this.end);

  /// From `[start, end]` or `{start, end}`; null for anything else or an
  /// empty/inverted range.
  static SkipRange? tryFromJson(dynamic json) {
    int? s, e;
    if (json is List && json.length >= 2) {
      s = _secs(json[0]);
      e = _secs(json[1]);
    } else if (json is Map) {
      s = _secs(json['start']);
      e = _secs(json['end']);
    }
    if (s == null || e == null || e <= s) return null;
    return SkipRange(s, e);
  }

  static int? _secs(dynamic v) =>
      v is num ? v.round() : int.tryParse(v?.toString() ?? '');

  Map<String, dynamic> toJson() => {'start': start, 'end': end};

  @override
  bool operator ==(Object other) =>
      other is SkipRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'SkipRange($start, $end)';
}
