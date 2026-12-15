import 'package:suraj_anime/app/model/episode_info.dart';

/// `03:12`, or `1:02:03` past an hour.
String formatPlayerTime(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Signed seek offset: `+1:20`, `-0:15`, `+0:00`.
String formatSeekDelta(int seconds) {
  final a = seconds.abs();
  final m = a ~/ 60;
  final s = (a % 60).toString().padLeft(2, '0');
  return '${seconds < 0 ? '-' : '+'}$m:$s';
}

/// `1×`, `1.25×`, `0.5×`.
String formatSpeed(double s) {
  final t = s == s.roundToDouble() ? s.toInt().toString() : s.toString();
  return '$t×';
}

/// Start/end fractions (0…1) of the intro and outro on the track.
List<(double, double)> scrubberMarks({
  SkipRange? intro,
  SkipRange? outro,
  required Duration duration,
}) {
  final total = duration.inMilliseconds / 1000;
  if (total <= 0) return const [];
  final out = <(double, double)>[];
  for (final r in [intro, outro]) {
    if (r == null || r.end <= r.start || r.start >= total) continue;
    out.add((
      (r.start / total).clamp(0.0, 1.0),
      (r.end / total).clamp(0.0, 1.0),
    ));
  }
  return out;
}

/// [seconds] kept inside the video: `0 … duration - 1 s`, so a seek never
/// lands on (or past) the end. An unknown duration only floors at 0.
int clampSeekSeconds(int seconds, Duration duration) {
  if (seconds < 0) return 0;
  if (duration <= Duration.zero) return seconds;
  final last = duration.inSeconds - 1;
  return seconds > last ? (last < 0 ? 0 : last) : seconds;
}

/// The quality label for a frame [height] px tall: the one of [labels]
/// (`720p`, `1080p`, ...) whose height is within 10 % of it, else
/// `${height}p`. Null for no height. What `Auto (720p)` shows.
String? qualityLabelForHeight(double height, Iterable<String> labels) {
  final h = height.round();
  if (h <= 0) return null;
  String? best;
  var bestGap = double.infinity;
  for (final label in labels) {
    final m = RegExp(r'^(\d+)p$').firstMatch(label);
    if (m == null) continue;
    final gap = (int.parse(m[1]!) - h).abs().toDouble();
    if (gap <= h * 0.1 && gap < bestGap) {
      best = label;
      bestGap = gap;
    }
  }
  return best ?? '${h}p';
}

/// The quality chip's text: `Auto (720p)` while Auto plays at a known
/// height, else [quality] itself.
String qualityDisplay(String quality, String? playing) =>
    quality == kQualityAutoLabel && playing != null
        ? '$quality ($playing)'
        : quality;

/// Mirrors `kQualityAuto` (kept here so this file needs no player import).
const kQualityAutoLabel = 'Auto';

const _kLanguageNames = <String, String>{
  'hi': 'Hindi',
  'ja': 'Japanese',
  'en': 'English',
  'ta': 'Tamil',
  'te': 'Telugu',
};

/// The three-letter spellings of [_kLanguageNames]' codes, as HLS masters
/// (`LANGUAGE="hin"`) tend to write them.
const _kThreeLetterCodes = <String, String>{
  'hin': 'hi',
  'jpn': 'ja',
  'eng': 'en',
  'tam': 'ta',
  'tel': 'te',
};

/// [code] as the one spelling a language is compared and saved by: lower
/// case, no region (`en-US` is `en`), `hin` and `hi` the same. Null when the
/// track says nothing (`und`, empty).
String? audioLanguageCode(String? code) {
  final language =
      (code ?? '').trim().toLowerCase().split(RegExp('[-_]')).first;
  if (language.isEmpty || language == 'und') return null;
  return _kThreeLetterCodes[language] ?? language;
}

/// What an audio track is called in the player: its own [label], else its
/// [language] by name (or the code in capitals), else `Track n`. [index] is
/// its place among the stream's tracks, from 0.
String audioTrackLabel({String? label, String? language, required int index}) {
  final own = label?.trim() ?? '';
  if (own.isNotEmpty) return own;
  final code = audioLanguageCode(language);
  if (code == null) return 'Track ${index + 1}';
  return _kLanguageNames[code] ?? code.toUpperCase();
}
