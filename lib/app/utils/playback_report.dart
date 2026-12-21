/// What a "Report a problem" tap sends to POST /playback/report on the Hindi
/// API. Pure Dart: test/playback_report_test.dart.
///
/// Ported from NooN, where it has run since 2026-11-26: Black Torch 1x2-1x5
/// pointed at a deleted video for an unknown length of time, and the operator
/// found out by being told in person. Reports land in the moderation page,
/// grouped by episode. Both of Kiro's catalogues report here: a Hindi episode
/// by its page path, a Sub/Dub episode by its anikoto episode id (which is
/// what `Episode.episodeLink` holds for that catalogue).
library;

/// The reasons the backend accepts. Kept short on purpose: this is asked of
/// someone whose episode just failed to play, and a long list reads as a
/// form.
///
/// [wrongLanguage] was added on 2026-12-21. Until then language shared a chip
/// with [wrongEpisode] ("Wrong episode or wrong language"), and of the 628
/// reports studied the day before, 7 of the 10 wrong_episode reports with a
/// note were about the language -- the other 60 could have been either. A
/// backend from before that date rejects the new value outright, so the
/// server side went out first.
enum PlaybackProblem {
  notPlaying('not_playing', "Video won't play"),
  wrongEpisode('wrong_episode', 'Wrong episode'),
  wrongLanguage('wrong_language', 'Wrong language / audio'),
  noAudio('no_audio', 'No sound'),
  other('other', 'Something else');

  /// The value sent to the backend. Changing one is a backend change too.
  final String wire;

  /// What the viewer reads on the sheet.
  final String label;

  const PlaybackProblem(this.wire, this.label);
}

/// The backend stores this much of a note and drops the rest.
const playbackReportNoteMax = 300;

/// [text] cut to at most [max] UTF-16 units without splitting a character
/// that takes two of them -- half an emoji is invalid text, and the backend
/// would store it as such.
String _cut(String text, int max) {
  if (text.length <= max) return text;
  final out = StringBuffer();
  var used = 0;
  for (final rune in text.runes) {
    final units = rune > 0xFFFF ? 2 : 1;
    if (used + units > max) break;
    out.writeCharCode(rune);
    used += units;
  }
  return out.toString();
}

/// The request body, or null when there is nothing to send: a report needs an
/// account to belong to and an episode to be about.
///
/// Optional fields are left out when empty rather than sent blank. [serverId]
/// is the embed url as the app holds it; the backend keeps only its host.
Map<String, dynamic>? playbackReportPayload({
  required String uid,
  required PlaybackProblem problem,
  required String episodeLink,
  String? detailUrl,
  String? animeTitle,
  String? serverId,
  String? serverLabel,
  String? note,
  String? appVersion,
}) {
  final account = uid.trim();
  final episode = episodeLink.trim();
  if (account.isEmpty || episode.isEmpty) return null;

  final body = <String, dynamic>{
    'uid': account,
    'reason': problem.wire,
    'episodeLink': episode,
  };
  void put(String key, String? value) {
    final v = value?.trim() ?? '';
    if (v.isNotEmpty) body[key] = v;
  }

  put('detailUrl', detailUrl);
  put('animeTitle', animeTitle);
  put('serverId', serverId);
  put('serverLabel', serverLabel);
  put('appVersion', appVersion);
  final trimmed = note?.trim() ?? '';
  if (trimmed.isNotEmpty) body['note'] = _cut(trimmed, playbackReportNoteMax);
  return body;
}
