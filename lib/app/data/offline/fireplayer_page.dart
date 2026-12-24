/// What the app reads off a fireplayer embed page (ravok / as-cdn / zephyrix)
/// beside the stream itself: its subtitle files.
///
/// The host's own player draws them on its page; the stream's playlist does
/// not mention them, so the native player has to be told. Pure Dart -- no
/// network -- so it is unit-tested (test/fireplayer_page_test.dart).
library;

import 'package:suraj_anime/app/model/episode_info.dart';

final _subtitleVar = RegExp(r'playerjsSubtitle\s*=\s*"([^"]*)"');
final _subtitleEntry = RegExp(r'\[([^\]]*)\]\s*(https?://[^,\s]+)');

/// The subtitle files a fireplayer page names, in its order:
///
///     var playerjsSubtitle = "[English]https://…jpg,[Hindi]https://…jpg";
///
/// The stream's playlist does not mention them. A name is often there more
/// than once (the full dialogue first, then other versions or only the signs
/// on screen); the later ones are numbered, as a track is picked by its name.
List<SubtitleTrack> fireplayerSubtitles(String html) {
  final list = _subtitleVar.firstMatch(html)?[1] ?? '';
  final seen = <String, int>{};
  return [
    for (final m in _subtitleEntry.allMatches(list))
      () {
        final said = m[1]!.trim();
        final name = said.isEmpty ? 'Subtitles' : said;
        final n = seen[name] = (seen[name] ?? 0) + 1;
        return SubtitleTrack(url: m[2]!, lang: n == 1 ? name : '$name $n');
      }(),
  ];
}

const _stamp = r'(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})';
final _cueTime = RegExp('^\\s*$_stamp\\s*-->\\s*$_stamp');
final _bareNumber = RegExp(r'^\s*\d+\s*$');
final _assTag = RegExp(r'\{\\[^}]*\}');
final _bidiMark = RegExp('[\u200e\u200f\u202a-\u202e]');

/// A leftover vector shape of an ASS file: `m 0 0 l 55 0 55 8 0 8`.
final _assDrawing = RegExp(r'^\s*m( -?[\d.]+){2}( [mlbnspc]|( -?[\d.]+))*\s*$');

/// A fireplayer subtitle file as WebVTT that video_player can read. The files
/// are SubRip (`00:00:01,480`), SubRip with short times (`0:00:01.48`) or
/// WebVTT, whatever the uploader had; its parser takes only the last. Cues
/// with nothing to read are dropped.
String fireplayerCaptionsToVtt(String text) {
  final out = StringBuffer('WEBVTT\n');
  String? time;
  var lines = <String>[];
  void flush() {
    if (time != null && lines.isNotEmpty) {
      out.write('\n$time\n${lines.join('\n')}\n');
    }
    lines = [];
  }

  String at(RegExpMatch m, int g) => '${(m[g] ?? '0').padLeft(2, '0')}:'
      '${m[g + 1]!.padLeft(2, '0')}:${m[g + 2]!.padLeft(2, '0')}.'
      '${m[g + 3]!.padRight(3, '0')}';

  var afterBlank = true;
  String? number;
  for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
    final m = _cueTime.firstMatch(raw);
    if (m != null) {
      number = null; // the cue's own number, not a line of the last cue
      flush();
      time = '${at(m, 1)} --> ${at(m, 5)}';
      afterBlank = false;
      continue;
    }
    if (number != null) {
      lines.add(number);
      number = null;
    }
    final line =
        raw.replaceAll(_assTag, '').replaceAll(_bidiMark, '').trim();
    if (line.isEmpty) {
      afterBlank = true;
      continue;
    }
    if (time == null || _assDrawing.hasMatch(line)) continue;
    if (afterBlank && _bareNumber.hasMatch(line)) {
      number = line;
    } else {
      lines.add(line);
    }
    afterBlank = false;
  }
  flush();
  return out.toString();
}
