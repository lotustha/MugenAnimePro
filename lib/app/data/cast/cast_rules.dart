/// What can be cast and how the TV is driven: pure Dart, no channel
/// (test/cast_rules_test.dart). The service and the views only wire these up.
library;

import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

/// A Cast device the phone can see.
class CastDevice {
  final String id;
  final String name;
  final String description;
  final bool selected;

  const CastDevice({
    required this.id,
    required this.name,
    this.description = '',
    this.selected = false,
  });

  static CastDevice? tryFrom(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final name = raw['name']?.toString() ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    return CastDevice(
      id: id,
      name: name,
      description: raw['description']?.toString() ?? '',
      selected: raw['selected'] == true,
    );
  }
}

/// The Cast session, as the SDK reports it.
enum CastSessionState { none, connecting, connected, ending, suspended, failed }

CastSessionState castSessionStateOf(Object? raw) => switch (raw) {
      'connecting' => CastSessionState.connecting,
      'connected' => CastSessionState.connected,
      'ending' => CastSessionState.ending,
      'suspended' => CastSessionState.suspended,
      'failed' => CastSessionState.failed,
      _ => CastSessionState.none,
    };

/// What the TV's player is doing.
enum CastPlayerState { idle, loading, buffering, playing, paused, unknown }

/// One audio or text track the TV knows for the loaded media.
class CastTrack {
  final int id;
  final String type; // audio | text | video | other
  final String name;
  final String lang;

  const CastTrack(this.id, this.type, this.name, this.lang);

  String get label {
    if (name.isNotEmpty) return name;
    if (lang.isNotEmpty) return lang.toUpperCase();
    return 'Track $id';
  }
}

/// One media status report from the TV (about once a second).
class CastStatus {
  final CastPlayerState player;

  /// Why the player is idle: `finished` (the episode ended), `error`,
  /// `canceled`, `interrupted`, or `none`.
  final String idleReason;
  final String contentId;
  final Duration position;
  final Duration duration;
  final double rate;
  final double volume;
  final bool muted;
  final List<CastTrack> tracks;
  final List<int> active;

  const CastStatus({
    this.player = CastPlayerState.unknown,
    this.idleReason = 'none',
    this.contentId = '',
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.rate = 1.0,
    this.volume = 0.5,
    this.muted = false,
    this.tracks = const [],
    this.active = const [],
  });

  static const empty = CastStatus();

  static CastStatus from(Map raw) {
    int ms(Object? v) => v is num && v.isFinite ? v.toInt() : 0;
    double d(Object? v, double fallback) =>
        v is num && v.isFinite ? v.toDouble() : fallback;
    final player = switch (raw['player']) {
      'idle' => CastPlayerState.idle,
      'loading' => CastPlayerState.loading,
      'buffering' => CastPlayerState.buffering,
      'playing' => CastPlayerState.playing,
      'paused' => CastPlayerState.paused,
      _ => CastPlayerState.unknown,
    };
    final tracks = <CastTrack>[
      for (final t in (raw['tracks'] as List? ?? const []))
        if (t is Map && t['id'] is num)
          CastTrack((t['id'] as num).toInt(), t['type']?.toString() ?? '',
              t['name']?.toString() ?? '', t['lang']?.toString() ?? ''),
    ];
    final duration = ms(raw['durationMs']);
    final position = ms(raw['positionMs']);
    return CastStatus(
      player: player,
      idleReason: raw['idleReason']?.toString() ?? 'none',
      contentId: raw['contentId']?.toString() ?? '',
      position: Duration(
          milliseconds: duration > 0
              ? position.clamp(0, duration)
              : (position < 0 ? 0 : position)),
      duration: Duration(milliseconds: duration < 0 ? 0 : duration),
      // Receivers report 0 while paused or buffering and some always do:
      // that is not a speed the viewer picked.
      rate: switch (d(raw['rate'], 1.0)) { > 0 && final r => r, _ => 1.0 },
      volume: d(raw['volume'], 0.5).clamp(0.0, 1.0),
      muted: raw['muted'] == true,
      tracks: tracks,
      active: [
        for (final a in (raw['active'] as List? ?? const []))
          if (a is num) a.toInt(),
      ],
    );
  }

  bool get finished =>
      player == CastPlayerState.idle && idleReason == 'finished';
  bool get failed => player == CastPlayerState.idle && idleReason == 'error';
  bool get playing => player == CastPlayerState.playing;

  List<CastTrack> get audioTracks =>
      tracks.where((t) => t.type == 'audio').toList();
  List<CastTrack> get textTracks =>
      tracks.where((t) => t.type == 'text').toList();
}

/// Whether [server] can be cast: the TV fetches the media itself, so only a
/// server with a direct stream can be -- a direct HLS source, or a fireplayer
/// embed whose stream the phone looks up. The same servers the native player
/// can play; web-only embeds cannot be cast.
bool serverCastable(Server server) =>
    server.sources.any((s) => s.type == 'hls' && s.file.isNotEmpty) ||
    fireplayerVideoId(server.serverId) != null;

/// The subtitle shown first on the TV: the viewer's last pick ([pref], a
/// track's lang, or `off`), else English, else none. An index into
/// [tracks], or null for none.
int? castSubtitleIndex(List<SubtitleTrack> tracks, String? pref) {
  if (pref == 'off' || tracks.isEmpty) return null;
  if (pref != null) {
    final i = tracks.indexWhere((t) => t.lang == pref);
    if (i >= 0) return i;
  }
  bool english(String lang) {
    final l = lang.toLowerCase();
    return l.startsWith('english') || l == 'en' || l == 'eng';
  }

  final e = tracks.indexWhere((t) => english(t.lang));
  return e >= 0 ? e : null;
}

/// Which skip button the remote shows at [position]: the intro's or the
/// outro's, while the playhead is inside it with more than a second left.
enum SkipKind { intro, outro }

({SkipKind kind, int to})? skipAt(
    Duration position, SkipRange? intro, SkipRange? outro) {
  final s = position.inMilliseconds / 1000.0;
  if (intro != null && s >= intro.start && s < intro.end - 1) {
    return (kind: SkipKind.intro, to: intro.end);
  }
  if (outro != null && s >= outro.start && s < outro.end - 1) {
    return (kind: SkipKind.outro, to: outro.end);
  }
  return null;
}

/// Saves the watch position at most every [every] while the TV plays.
class ProgressThrottle {
  ProgressThrottle({this.every = const Duration(seconds: 5)});

  final Duration every;
  DateTime? _last;

  bool shouldSave(DateTime now) {
    final last = _last;
    if (last != null && now.difference(last) < every) return false;
    _last = now;
    return true;
  }

  void reset() => _last = null;
}

/// TV text scale for the native player's subtitle size names.
double castTextScale(String sizeName) => switch (sizeName) {
      'small' => 0.85,
      'large' => 1.35,
      _ => 1.1,
    };

/// `12:04` / `1:02:09`.
String castClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

// ── Casting outside the watch page ──────────────────────────────────────────

/// How long the TV's episode is remembered for "Resume on TV", and how long
/// its cast ad counts: a restart within it neither forgets nor asks again.
const Duration kCastMemory = Duration(hours: 6);

/// What was last put on the TV, kept across restarts: the Home bar offers to
/// resume it when the app comes back to a TV still in its session.
class LastCast {
  final String episodeKey;
  final String series;
  final String episodeLabel;
  final String poster;
  final Duration position;
  final Duration duration;
  final DateTime savedAt;

  /// The episode after it, as a watch-page target (`/episode/<slug>-1x6`),
  /// and its label; empty when nothing follows in the season.
  final String nextPath;
  final String nextLabel;

  /// The title it belongs to (its detail path or Sub/Dub id) and whether
  /// that title is 18+, as the cast knew them: what the 18+ lock goes by to
  /// keep the offer off Home. Empty and false on a record stored before
  /// these were kept.
  final String titlePath;
  final bool isAdult;

  const LastCast({
    required this.episodeKey,
    required this.series,
    required this.episodeLabel,
    required this.poster,
    required this.position,
    required this.duration,
    required this.savedAt,
    this.nextPath = '',
    this.nextLabel = '',
    this.titlePath = '',
    this.isAdult = false,
  });

  bool freshAt(DateTime now) =>
      episodeKey.isNotEmpty && now.difference(savedAt) < kCastMemory;

  LastCast at(Duration p, Duration d, DateTime now) => LastCast(
        episodeKey: episodeKey,
        series: series,
        episodeLabel: episodeLabel,
        poster: poster,
        position: p,
        duration: d > Duration.zero ? d : duration,
        savedAt: now,
        nextPath: nextPath,
        nextLabel: nextLabel,
        titlePath: titlePath,
        isAdult: isAdult,
      );

  Map<String, Object> toJson() => {
        'key': episodeKey,
        'series': series,
        'label': episodeLabel,
        'poster': poster,
        'pos': position.inMilliseconds,
        'dur': duration.inMilliseconds,
        'at': savedAt.millisecondsSinceEpoch,
        'nextPath': nextPath,
        'nextLabel': nextLabel,
        'title': titlePath,
        'adult': isAdult,
      };

  static LastCast? tryFrom(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    final at = raw['at'];
    if (key is! String || key.isEmpty || at is! int) return null;
    int ms(Object? v) => v is int && v > 0 ? v : 0;
    String str(Object? v) => v is String ? v : '';
    return LastCast(
      episodeKey: key,
      series: str(raw['series']),
      episodeLabel: str(raw['label']),
      poster: str(raw['poster']),
      position: Duration(milliseconds: ms(raw['pos'])),
      duration: Duration(milliseconds: ms(raw['dur'])),
      savedAt: DateTime.fromMillisecondsSinceEpoch(at),
      nextPath: str(raw['nextPath']),
      nextLabel: str(raw['nextLabel']),
      titlePath: str(raw['title']),
      isAdult: raw['adult'] == true,
    );
  }
}

/// The episodes whose cast ad was watched, by key, with when: a key counts
/// for [kCastMemory]. Returns the map without the stale ones.
Map<String, int> freshCastPaid(Map raw, DateTime now) => {
      for (final e in raw.entries)
        if (e.key is String &&
            e.value is int &&
            now.millisecondsSinceEpoch - (e.value as int) <
                kCastMemory.inMilliseconds)
          e.key as String: e.value as int,
    };
