/// A comment ban as the server reports it, and the countdown to its end.
///
/// The backend (`comment_bans.php`) answers `GET /comments/ban-status` and every
/// blocked comment, reply, report and party-chat post with the same payload:
/// `{banned, rule, ruleTitle, ruleText, reason, evidence[], createdAt,
/// expiresAt, permanent, remainingSeconds, serverNow}`. A ban stops commenting
/// only; watching is never affected.
library;

/// One of the account's own comments (or party messages) a moderator cited,
/// copied exactly as written before it was deleted.
class BanEvidence {
  final String body;
  final String? title;
  final int? season;
  final int? episode;
  final bool fromPartyChat;
  final DateTime? createdAt;

  const BanEvidence({
    required this.body,
    this.title,
    this.season,
    this.episode,
    this.fromPartyChat = false,
    this.createdAt,
  });

  static BanEvidence? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final body = raw['body'];
    if (body is! String || body.isEmpty) return null;
    final title = raw['title'];
    return BanEvidence(
      body: body,
      title: title is String && title.trim().isNotEmpty ? title.trim() : null,
      season: _int(raw['season']),
      episode: _int(raw['episode']),
      fromPartyChat: raw['source'] == 'party',
      createdAt: _date(raw['createdAt']),
    );
  }

  /// "One Piece · S2 E7", "Naruto · Episode 12", "Watch party chat", or null.
  String? get context {
    final where = <String>[
      if (title != null) title!,
      if (episode != null)
        season != null && season! > 1
            ? 'S$season E$episode'
            : 'Episode $episode',
      if (fromPartyChat) 'Watch party chat',
    ];
    return where.isEmpty ? null : where.join(' · ');
  }
}

/// An active (or just-ended) comment ban.
///
/// The countdown runs on the server's clock, never the phone's: [serverNow] is
/// the server time when the answer arrived, and a monotonic stopwatch started
/// at that moment advances it. Moving the phone's date forward therefore
/// cannot end a ban early. (A monotonic clock can lag across deep sleep; that
/// only ever shows *more* time left, and the next status refresh corrects it.)
class CommentBan {
  final String rule;
  final String ruleTitle;
  final String ruleText;
  final String? reason;
  final List<BanEvidence> evidence;
  final DateTime? createdAt;

  /// Null for a permanent ban.
  final DateTime? expiresAt;
  final DateTime serverNow;

  final Duration Function() _elapsed;

  CommentBan({
    required this.rule,
    required this.ruleTitle,
    required this.ruleText,
    this.reason,
    this.evidence = const [],
    this.createdAt,
    this.expiresAt,
    required this.serverNow,
    Duration Function()? elapsedSinceReceipt,
  }) : _elapsed = elapsedSinceReceipt ?? _startStopwatch();

  static Duration Function() _startStopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  bool get permanent => expiresAt == null;

  /// The server's "now", as best this device can tell.
  DateTime get serverNowEstimate => serverNow.add(_elapsed());

  /// Time left, never negative; null for a permanent ban.
  Duration? get remaining {
    final end = expiresAt;
    if (end == null) return null;
    final left = end.difference(serverNowEstimate);
    return left.isNegative ? Duration.zero : left;
  }

  bool get isExpired {
    final left = remaining;
    return left != null && left == Duration.zero;
  }

  /// Parses the payload; null when it does not describe a ban in force.
  ///
  /// `remainingSeconds` is preferred over `expiresAt - serverNow` when both are
  /// present, because it is what the server itself computed.
  static CommentBan? fromJson(Object? raw,
      {Duration Function()? elapsedSinceReceipt}) {
    if (raw is! Map || raw['banned'] != true) return null;
    final serverNow = _date(raw['serverNow']) ?? DateTime.now().toUtc();
    DateTime? expiresAt = _date(raw['expiresAt']);
    final secs = _int(raw['remainingSeconds']);
    if (raw['permanent'] == true) {
      expiresAt = null;
    } else if (secs != null) {
      expiresAt = serverNow.add(Duration(seconds: secs));
    }
    final evidence = raw['evidence'] is List
        ? (raw['evidence'] as List)
            .map(BanEvidence.fromJson)
            .whereType<BanEvidence>()
            .toList(growable: false)
        : const <BanEvidence>[];
    final reason = raw['reason'];
    return CommentBan(
      rule: _str(raw['rule']) ?? 'other',
      ruleTitle: _str(raw['ruleTitle']) ?? 'Community rules',
      ruleText: _str(raw['ruleText']) ?? '',
      reason:
          reason is String && reason.trim().isNotEmpty ? reason.trim() : null,
      evidence: evidence,
      createdAt: _date(raw['createdAt']),
      expiresAt: expiresAt,
      serverNow: serverNow,
      elapsedSinceReceipt: elapsedSinceReceipt,
    );
  }

  /// The `ban` object of a blocked post's error body
  /// (`{status:'error', code:'comment_banned', ban:{...}}` from the comment
  /// endpoints, `{error, code, ban}` from party.php), or null.
  static CommentBan? fromErrorBody(Object? body,
      {Duration Function()? elapsedSinceReceipt}) {
    if (body is! Map || body['code'] != 'comment_banned') return null;
    return fromJson(body['ban'], elapsedSinceReceipt: elapsedSinceReceipt);
  }
}

/// "2d 4h 13m", "4h 13m 20s", "13m 20s", "20s".
///
/// Seconds appear once the ban is under a day, so the countdown visibly ticks;
/// above that a ticking seconds column would only be noise.
String formatBanRemaining(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final days = d.inDays;
  final hours = d.inHours % 24;
  final minutes = d.inMinutes % 60;
  final seconds = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (days > 0) return '${days}d ${hours}h ${two(minutes)}m';
  if (d.inHours > 0) return '${hours}h ${two(minutes)}m ${two(seconds)}s';
  if (d.inMinutes > 0) return '${minutes}m ${two(seconds)}s';
  return '${seconds}s';
}

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;
