import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';

// Shapes taken from a live as-cdn26.top master/media playlist (2026-08-28).
const _master = '''
#EXTM3U
#EXT-X-VERSION:3
## [ FirePlayer ] by Neron (c) 2018~ | firevideoplayer.com ##
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="jpn",NAME="Japanese",DEFAULT=NO,AUTOSELECT=YES,URI="/hls/JPNAUDIO"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="hin",NAME="Hindi",DEFAULT=NO,AUTOSELECT=YES,URI="/hls/HINAUDIO"
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=150000,RESOLUTION=426x240,NAME="240p",CODECS="avc1.4D400D,mp4a.40.2",AUDIO="audio"
/hls/VID240
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1500000,RESOLUTION=1280x720,NAME="720p",CODECS="avc1.64001F,mp4a.40.2",AUDIO="audio"
/hls/VID720
''';

const _masterNoAudio = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=150000,RESOLUTION=426x240,NAME="240p",CODECS="avc1.4D400D,mp4a.40.2"
/hls/VID240
''';

const _media = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:2
#EXT-X-MEDIA-SEQUENCE:0
#EXTINF:2.002133,
https://as-cdn26.top/p/SEG0.js
#EXTINF:2.002133,
https://as-cdn27.top/p/SEG1.css
#EXTINF:1.501500,
/p/SEG2.woff
#EXT-X-ENDLIST
''';

const _encryptedMedia = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:2
#EXT-X-KEY:METHOD=AES-128,URI="https://evil/key"
#EXTINF:2.0,
https://as-cdn26.top/p/SEG0.js
#EXT-X-ENDLIST
''';

final _base = Uri.parse(
    'https://as-cdn26.top/cdn/hls/abc123/master.m3u8?md5=x&expires=1');

void main() {
  group('HlsMaster.parse', () {
    final m = HlsMaster.parse(_master, _base);

    test('finds both variants with attributes', () {
      expect(m.variants, hasLength(2));
      expect(m.variants[0].name, '240p');
      expect(m.variants[0].bandwidth, 150000);
      expect(m.variants[0].resolution, '426x240');
      expect(m.variants[0].codecs, 'avc1.4D400D,mp4a.40.2');
      expect(m.variants[1].name, '720p');
    });

    test('resolves site-relative URIs against the master URL host', () {
      expect(m.variants[0].uri.toString(), 'https://as-cdn26.top/hls/VID240');
      expect(m.audios[1].uri.toString(), 'https://as-cdn26.top/hls/HINAUDIO');
    });

    test('finds the audio renditions with language and name', () {
      expect(m.audios, hasLength(2));
      expect(m.audios[0].lang, 'jpn');
      expect(m.audios[1].name, 'Hindi');
    });

    test('a master without audio renditions parses to an empty audio list',
        () {
      final na = HlsMaster.parse(_masterNoAudio, _base);
      expect(na.audios, isEmpty);
      expect(na.variants, hasLength(1));
    });
  });

  group('pickDefaultAudio', () {
    test('prefers Hindi', () {
      final m = HlsMaster.parse(_master, _base);
      expect(pickDefaultAudio(m.audios)?.name, 'Hindi');
    });

    test('falls back to the first rendition', () {
      final m = HlsMaster.parse(
          _master.replaceAll('hin', 'tam').replaceAll('Hindi', 'Tamil'),
          _base);
      expect(pickDefaultAudio(m.audios)?.name, 'Japanese');
    });

    test('returns null for none', () {
      expect(pickDefaultAudio(const []), isNull);
    });

    test('the preferred language first, then English, then the first', () {
      final three = HlsMaster.parse(
          _master.replaceFirst(
              '#EXT-X-STREAM-INF',
              '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="tam",'
                  'NAME="Tamil",URI="/hls/TAMAUDIO"\n#EXT-X-STREAM-INF'),
          _base);
      expect(pickDefaultAudio(three.audios, preferredLanguage: 'ta')?.name,
          'Tamil');
      expect(pickDefaultAudio(three.audios, preferredLanguage: 'ja')?.name,
          'Japanese');
      // Not in the master and no English: the first rendition.
      expect(pickDefaultAudio(three.audios, preferredLanguage: 'ml')?.name,
          'Japanese');
    });

    test('the last hand pick, when no language was chosen', () {
      final m = HlsMaster.parse(_master, _base);
      expect(
          pickDefaultAudio(m.audios,
                  handPick: const AudioPick(language: 'ja', label: 'Japanese'))
              ?.name,
          'Japanese');
    });
  });

  group('HlsMedia.parse', () {
    final media = HlsMedia.parse(_media, _base);

    test('collects segments in order, resolving relative URLs', () {
      expect(media.segments.map((s) => s.toString()).toList(), [
        'https://as-cdn26.top/p/SEG0.js',
        'https://as-cdn27.top/p/SEG1.css',
        'https://as-cdn26.top/p/SEG2.woff',
      ]);
    });

    test('keeps per-segment durations and target duration', () {
      expect(media.durations, [2.002133, 2.002133, 1.501500]);
      expect(media.targetDuration, 2);
      expect(media.hasEndList, isTrue);
    });

    test('flags a playlist with no ENDLIST', () {
      final open = HlsMedia.parse(
          _media.replaceAll('#EXT-X-ENDLIST\n', ''), _base);
      expect(open.hasEndList, isFalse);
    });

    test('throws UnsupportedPlaylist on encryption', () {
      expect(() => HlsMedia.parse(_encryptedMedia, _base),
          throwsA(isA<UnsupportedPlaylist>()));
    });
  });

  group('rewriting', () {
    final m = HlsMaster.parse(_master, _base);

    test('rewriteMaster points at local playlists and keeps attributes', () {
      final out = rewriteMaster(m.variants[0], m.audios[1]);
      expect(out, '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="hin",NAME="Hindi",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=150000,RESOLUTION=426x240,NAME="240p",CODECS="avc1.4D400D,mp4a.40.2",AUDIO="audio"
video.m3u8
''');
    });

    test('rewriteMaster without audio omits the audio plumbing', () {
      final na = HlsMaster.parse(_masterNoAudio, _base);
      final out = rewriteMaster(na.variants[0], null);
      expect(out, '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=150000,RESOLUTION=426x240,NAME="240p",CODECS="avc1.4D400D,mp4a.40.2"
video.m3u8
''');
    });

    test('rewriteMedia replaces URIs with local segment names', () {
      final media = HlsMedia.parse(_media, _base);
      final out = rewriteMedia(media, 'v');
      expect(out, '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:2
#EXT-X-MEDIA-SEQUENCE:0
#EXTINF:2.002133,
v_00000.ts
#EXTINF:2.002133,
v_00001.ts
#EXTINF:1.5015,
v_00002.ts
#EXT-X-ENDLIST
''');
    });
  });

  // The native player's quality switch on a master with separate audio: a
  // variant's own playlist is video only, so it plays this instead.
  group('singleVariantMaster', () {
    final v720 = Uri.parse('https://as-cdn26.top/hls/VID720');
    late final cut = singleVariantMaster(_master, _base, v720)!;
    late final lines = cut.split('\n');

    test('is a playlist that keeps the header lines', () {
      expect(lines.first, '#EXTM3U');
      expect(lines, contains('#EXT-X-VERSION:3'));
    });

    test('keeps only the chosen variant, tag untouched, URI absolute', () {
      expect(lines.where((l) => l.startsWith('#EXT-X-STREAM-INF:')), [
        '#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1500000,RESOLUTION=1280x720,'
            'NAME="720p",CODECS="avc1.64001F,mp4a.40.2",AUDIO="audio"',
      ]);
      expect(lines.where((l) => l.isNotEmpty && !l.startsWith('#')),
          ['https://as-cdn26.top/hls/VID720']);
      final at = lines.indexWhere((l) => l.startsWith('#EXT-X-STREAM-INF:'));
      expect(lines[at + 1], 'https://as-cdn26.top/hls/VID720');
    });

    test('keeps every audio rendition, attributes untouched, URI absolute',
        () {
      expect(lines.where((l) => l.startsWith('#EXT-X-MEDIA:')), [
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="jpn",'
            'NAME="Japanese",DEFAULT=NO,AUTOSELECT=YES,'
            'URI="https://as-cdn26.top/hls/JPNAUDIO"',
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="hin",'
            'NAME="Hindi",DEFAULT=NO,AUTOSELECT=YES,'
            'URI="https://as-cdn26.top/hls/HINAUDIO"',
      ]);
    });

    test('reads back the same from any base URL', () {
      final m = HlsMaster.parse(cut, Uri.parse('https://elsewhere.invalid/'));
      expect(m.variants.single.name, '720p');
      expect(m.variants.single.uri, v720);
      expect(m.audios.map((a) => a.lang), ['jpn', 'hin']);
      expect(m.audios.map((a) => a.uri.host).toSet(), {'as-cdn26.top'});
    });

    test('resolves playlist-relative URIs against the master URL', () {
      const relative = '''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Hindi",URI="audio/hin.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=854x480,AUDIO="a"
480/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720,AUDIO="a"
720/index.m3u8
''';
      final m = HlsMaster.parse(relative, _base);
      final out = singleVariantMaster(relative, _base, m.variants[0].uri)!;
      expect(
          out,
          contains(
              'URI="https://as-cdn26.top/cdn/hls/abc123/audio/hin.m3u8"'));
      expect(out.split('\n'),
          contains('https://as-cdn26.top/cdn/hls/abc123/480/index.m3u8'));
      expect(out, isNot(contains('720/index.m3u8')));
    });

    test('drops trick-play streams, which name the other variants', () {
      const withIframes = '''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Hindi",URI="/a/hin"
#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=80000,URI="/i/240"
#EXT-X-STREAM-INF:BANDWIDTH=150000,RESOLUTION=426x240,AUDIO="a"
/v/240
#EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720,AUDIO="a"
/v/720
''';
      final out = singleVariantMaster(
          withIframes, _base, Uri.parse('https://as-cdn26.top/v/720'))!;
      expect(out, isNot(contains('I-FRAME')));
      expect(out, isNot(contains('/v/240')));
    });

    test('reads CRLF playlists', () {
      final out = singleVariantMaster(
          _master.replaceAll('\n', '\r\n'), _base, v720)!;
      expect(out, isNot(contains('\r')));
      expect(HlsMaster.parse(out, _base).variants.single.uri, v720);
    });

    test('a variant listed twice is kept once', () {
      const twice = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720
/v/720
#EXT-X-STREAM-INF:BANDWIDTH=1400000,RESOLUTION=1280x720
/v/720
#EXT-X-STREAM-INF:BANDWIDTH=150000,RESOLUTION=426x240
/v/240
''';
      final out = singleVariantMaster(
          twice, _base, Uri.parse('https://as-cdn26.top/v/720'))!;
      expect(HlsMaster.parse(out, _base).variants.single.bandwidth, 1500000);
    });

    test('is null for a variant the master does not list', () {
      expect(
          singleVariantMaster(
              _master, _base, Uri.parse('https://as-cdn26.top/hls/VID1080')),
          isNull);
    });

    // URI="" is a rendition with no playlist of its own: its sound is in the
    // variant. Resolved, it would become the master's own URL.
    test('leaves an empty rendition URI empty', () {
      const muxed = '''#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="jpn",NAME="Japanese",DEFAULT=YES,URI=""
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="hin",NAME="Hindi",URI="/a/hin"
#EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720,AUDIO="a"
/v/720
#EXT-X-STREAM-INF:BANDWIDTH=150000,RESOLUTION=426x240,AUDIO="a"
/v/240
''';
      final out = singleVariantMaster(
          muxed, _base, Uri.parse('https://as-cdn26.top/v/720'))!;
      expect(
          out.split('\n'),
          contains('#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",LANGUAGE="jpn",'
              'NAME="Japanese",DEFAULT=YES,URI=""'));
      expect(out, isNot(contains(_base.toString())));
      expect(out, contains('URI="https://as-cdn26.top/a/hin"'));
      // Read back, it is still one playlist rendition plus the muxed one.
      expect(
          HlsMaster.parse(out, Uri.parse('https://elsewhere.invalid/'))
              .audios
              .map((a) => a.name),
          ['Hindi']);
    });
  });

  group('helpers', () {
    test('segmentName pads to five digits', () {
      expect(segmentName('v', 0), 'v_00000.ts');
      expect(segmentName('a', 681), 'a_00681.ts');
    });

    test('progressOf averages across both renditions by segment count', () {
      expect(progressOf(0, 100, 0, 100), 0.0);
      expect(progressOf(100, 100, 100, 100), 1.0);
      expect(progressOf(50, 100, 0, 100), 0.25);
      expect(progressOf(0, 0, 0, 0), 0.0);
    });
  });
}
