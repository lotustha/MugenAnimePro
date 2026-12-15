import 'package:timeago/timeago.dart' as timeago;

/// "4 days ago" from a comment's timestamps.
///
/// Prefers [ageSeconds], which the database measured against its own clock, so
/// no timezone enters the answer at all. The two string forms are fallbacks for
/// a server that predates that field, and both can be read in the wrong zone:
/// [iso] is only as good as the server's PHP timezone, and [mysql] carries no
/// zone whatsoever.
///
/// Reads [iso] before [mysql]. A comment row carries both
/// because they answer different questions: `createdAtIso` is an instant, while
/// `createdAt` is a bare `Y-m-d H:i:s` with no zone at all — and
/// `DateTime.parse` reads that as device-local, which renders as hours in the
/// future for anyone sitting east of the VPS. The fallback therefore forces UTC
/// rather than trusting the string, which is right for a server on UTC and no
/// worse than the alternative for one that is not.
///
/// Returns null rather than a guess when neither parses. A comment with no
/// legible age should show no age; inventing "just now" for a year-old comment
/// is worse than the blank.
String? relativeTimeLabel({int? ageSeconds, String? iso, String? mysql}) {
  final when = ageSeconds != null && ageSeconds >= 0
      ? DateTime.now().subtract(Duration(seconds: ageSeconds))
      : (_parseInstant(iso) ?? _parseAsUtc(mysql));
  if (when == null) return null;

  // A device clock a few seconds ahead of the server is ordinary, and timeago
  // renders that as "in a moment" — which, beside a comment that plainly
  // already exists, reads as a bug.
  if (when.isAfter(DateTime.now())) return 'just now';
  return timeago.format(when);
}

DateTime? _parseInstant(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  return DateTime.tryParse(raw.trim())?.toLocal();
}

DateTime? _parseAsUtc(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  // '2026-08-19 10:04:12' -> '2026-08-19T10:04:12Z'
  return DateTime.tryParse('${raw.trim().replaceFirst(' ', 'T')}Z')?.toLocal();
}

/// Seconds into an episode as `12:04`, or `1:02:33` once past the hour.
///
/// A label only. The app has no way to seek the embedded player, so a timecode
/// that looked tappable would be a dead affordance.
String formatPlaybackPosition(int seconds) {
  final total = seconds < 0 ? 0 : seconds;
  String pad(int v) => v.toString().padLeft(2, '0');
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final secs = total % 60;
  return hours > 0
      ? '$hours:${pad(minutes)}:${pad(secs)}'
      : '$minutes:${pad(secs)}';
}
