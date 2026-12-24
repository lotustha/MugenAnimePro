import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_page.dart';
import 'package:video_player/video_player.dart';

void main() {
  group('subtitles', () {
    test('read in the page order, repeated names numbered', () {
      final t = fireplayerSubtitles('<script>var playerjsSubtitle = '
          '"[English]https://c/p/a.jpg,[English]https://c/p/b.jpg,'
          '[Hindi]https://c/p/c.jpg"; var playerjsDefaultSubtitle = "English";');
      expect(t.map((e) => '${e.lang}=${e.url}'), [
        'English=https://c/p/a.jpg',
        'English 2=https://c/p/b.jpg',
        'Hindi=https://c/p/c.jpg',
      ]);
    });

    test('none', () {
      expect(fireplayerSubtitles('var playerjsSubtitle = "";'), isEmpty);
      expect(fireplayerSubtitles(''), isEmpty);
    });

    List<String> cues(String text) => [
          for (final c in WebVTTCaptionFile(fireplayerCaptionsToVtt(text)).captions)
            '${c.start.inMilliseconds}-${c.end.inMilliseconds} ${c.text}'
        ];

    test('every form the host serves', () {
      const want = ['1480-2770 Sorry!', '2770-4400 One\nTwo'];
      expect(cues('1\n0:00:01.48 --> 0:00:02.77\nSorry!\n\n2\n0:00:02.77 --> 0:00:04.40\nOne\nTwo\n'), want);
      expect(cues('\ufeff1\r\n00:00:01,480 --> 00:00:02,770\r\nSorry!\r\n\r\n2\r\n00:00:02,770 --> 00:00:04,400\r\nOne\r\nTwo\r\n'), want);
      expect(cues('WEBVTT\n\n00:01.480 --> 00:02.770 align:center\nSorry!\n\n00:02.770 --> 00:04.400\n<i>One</i>\nTwo'), want);
    });

    test('shapes, tags and empty cues are not text; a number can be', () {
      expect(cues('1\n0:00:00.01 --> 0:00:04.99\n\n\n'), isEmpty);
      expect(cues('1\n0:00:01.00 --> 0:00:02.00\nm 0 0 l 55 0 55 8 0 8\n\n'
          '2\n0:00:03.00 --> 0:00:04.00\n{\\an8}Class\n\n'
          '3\n0:00:05.00 --> 0:00:06.00\n42\n'),
          ['3000-4000 Class', '5000-6000 42']);
    });
  });
}
