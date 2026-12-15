/// The subtitles a download keeps beside its video, as the offline player
/// draws them (test/offline_captions_test.dart). Ported from NooN.
library;

import 'dart:isolate';

import 'package:video_player/video_player.dart';

/// [cues] cut so that no two overlap: wherever several cues are on at once,
/// one cue carrying all their lines, in file order.
///
/// video_player draws ONE caption at a time -- the first in the list whose
/// range covers the position -- so a line that overlaps an earlier one is
/// shown late, cut short, or (inside it) never. Real Sub tracks have such
/// cues (a sign over speech, two speakers at once). Merged here, the
/// first-match rule finds every line that is on.
///
/// The list itself when nothing overlaps, which is nearly always.
List<Caption> mergeOverlappingCaptions(List<Caption> cues) {
  if (!_overlaps(cues)) return cues;
  final points = <Duration>{
    for (final c in cues) ...[c.start, c.end],
  }.toList()
    ..sort();
  final out = <Caption>[];
  for (var i = 0; i + 1 < points.length; i++) {
    final from = points[i];
    final to = points[i + 1];
    // Boundaries are every cue's start and end, so a cue that covers any of
    // this stretch covers all of it.
    final lines = [
      for (final c in cues)
        if (c.start <= from && c.end >= to) c.text,
    ];
    if (lines.isEmpty) continue;
    final text = lines.join('\n');
    final last = out.isEmpty ? null : out.last;
    if (last != null && last.end == from && last.text == text) {
      out[out.length - 1] = Caption(
          number: last.number, start: last.start, end: to, text: text);
    } else {
      out.add(
          Caption(number: out.length + 1, start: from, end: to, text: text));
    }
  }
  return out;
}

bool _overlaps(List<Caption> cues) {
  final byStart = [...cues]..sort((a, b) => a.start.compareTo(b.start));
  var end = Duration.zero;
  for (var i = 0; i < byStart.length; i++) {
    final c = byStart[i];
    if (i > 0 && c.start < end) return true;
    if (c.end > end) end = c.end;
  }
  return false;
}

/// A caption file whose cues were read once and are kept as they are.
class OfflineCaptionFile extends ClosedCaptionFile {
  @override
  final List<Caption> captions;
  OfflineCaptionFile(this.captions);
}

/// Reads a WebVTT file into the cues the player draws, off the UI isolate:
/// video_player's parser runs an HTML parser twice per cue, and a track has
/// hundreds. Never throws; a file that is not WebVTT has no cues.
Future<OfflineCaptionFile> parseOfflineCaptions(String content) async {
  try {
    return OfflineCaptionFile(await Isolate.run(() =>
        mergeOverlappingCaptions(WebVTTCaptionFile(content).captions)));
  } catch (_) {
    return OfflineCaptionFile(const []);
  }
}
