import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/offline_captions.dart';
import 'package:video_player/video_player.dart';

Caption _c(int n, int fromMs, int toMs, String text) => Caption(
    number: n,
    start: Duration(milliseconds: fromMs),
    end: Duration(milliseconds: toMs),
    text: text);

/// What the offline player draws at [ms]: the FIRST cue covering it, as
/// video_player does.
String _shownAt(List<Caption> cues, int ms) {
  final at = Duration(milliseconds: ms);
  for (final c in cues) {
    if (c.start <= at && c.end >= at) return c.text;
  }
  return '';
}

void main() {
  group('mergeOverlappingCaptions', () {
    test('cues that do not overlap come back as they are', () {
      final cues = [_c(1, 0, 1000, 'a'), _c(2, 1000, 2000, 'b')];
      expect(identical(mergeOverlappingCaptions(cues), cues), isTrue);
    });

    test('a sign over speech: both lines are on while both are', () {
      final merged = mergeOverlappingCaptions([
        _c(1, 0, 4000, 'Speech'),
        _c(2, 1000, 2000, 'SIGN'),
      ]);
      expect(_shownAt(merged, 500), 'Speech');
      expect(_shownAt(merged, 1500), 'Speech\nSIGN');
      expect(_shownAt(merged, 3000), 'Speech');
    });

    test('a line that starts inside another is not shown late', () {
      final merged = mergeOverlappingCaptions([
        _c(1, 0, 3000, 'A'),
        _c(2, 2000, 5000, 'B'),
      ]);
      expect(_shownAt(merged, 2500), 'A\nB');
      expect(_shownAt(merged, 4000), 'B');
    });
  });

  test('parseOfflineCaptions reads MM:SS cues, drops tags, merges overlaps',
      () async {
    const vtt = 'WEBVTT\n\n'
        '00:02.160 --> 00:06.860\n<b>Do it!</b>\n\n'
        '00:04.000 --> 00:05.000\nSIGN\n';
    final file = await parseOfflineCaptions(vtt);
    expect(_shownAt(file.captions, 3000), 'Do it!');
    expect(_shownAt(file.captions, 4500), 'Do it!\nSIGN');
  });

  test('parseOfflineCaptions never throws on something that is not VTT',
      () async {
    final file = await parseOfflineCaptions('<html>nope</html>');
    expect(file.captions, isEmpty);
  });
}
