import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';

void main() {
  group('fireplayerVideoId', () {
    test('extracts the 32-hex id from a fireplayer embed URL', () {
      expect(
        fireplayerVideoId(
            'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74'),
        'eb163727917cbba1eea208541a643e74',
      );
    });

    test('ignores query-string noise', () {
      expect(
        fireplayerVideoId(
            'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74?autoPlay=1&oa=1'),
        'eb163727917cbba1eea208541a643e74',
      );
    });

    test('accepts uppercase hex', () {
      expect(
        fireplayerVideoId(
            'https://play.zephyrflick.top/video/EB163727917CBBA1EEA208541A643E74'),
        'EB163727917CBBA1EEA208541A643E74',
      );
    });

    test('rejects abyss embeds', () {
      expect(
          fireplayerVideoId('https://zplay.abyssplayer.com/ehzGBf66e?p=1'),
          isNull);
    });

    test('rejects non-video paths and garbage', () {
      expect(fireplayerVideoId('https://as-cdn26.top/p/whatever'), isNull);
      expect(fireplayerVideoId('not a url'), isNull);
      expect(fireplayerVideoId(''), isNull);
    });
  });

  group('getVideoEndpoint', () {
    test('is the player index on the embed host', () {
      expect(
        getVideoEndpoint(
                'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74')
            .toString(),
        'https://as-cdn26.top/player/index.php',
      );
    });
  });

  group('fireplayerHeaders', () {
    final h = fireplayerHeaders(
        'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74');

    test('carries the ajax marker and origin the player checks', () {
      expect(h['X-Requested-With'], 'XMLHttpRequest');
      expect(h['Origin'], 'https://as-cdn26.top');
      expect(h['Referer'],
          'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74');
      expect(h['User-Agent'], contains('Chrome'));
    });
  });

  // What the downloads have always sent for the master, the variant and
  // audio playlists and every segment. The host answers 403 to the ajax set.
  group('fireplayerMediaHeaders', () {
    const embed =
        'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74?autoPlay=1';

    test('is exactly a desktop UA and the embed host as Referer', () {
      expect(fireplayerMediaHeaders(embed), {
        'User-Agent': fireplayerDesktopUa,
        'Referer': 'https://as-cdn26.top/',
      });
    });

    test('follows the embed host, not a fixed one', () {
      final headers = fireplayerMediaHeaders(
          'https://play.zephyrflick.top/video/EB163727917CBBA1EEA208541A643E74');
      expect(headers['Referer'], 'https://play.zephyrflick.top/');
    });

    test('hands out a fresh map each time', () {
      final a = fireplayerMediaHeaders(embed)..['X-Extra'] = '1';
      expect(fireplayerMediaHeaders(embed).containsKey('X-Extra'), isFalse);
      expect(a, hasLength(3));
    });
  });

  group('GetVideoResult', () {
    test('parses the fireplayer getVideo response', () {
      final r = GetVideoResult.fromJson({
        'hls': true,
        'securedLink':
            'https://as-cdn26.top/cdn/hls/abc/master.m3u8?md5=x&expires=1',
        'videoImage': 'https://as-cdn26.top/p/poster.jpg',
      });
      expect(r.hls, isTrue);
      expect(r.securedLink, contains('master.m3u8'));
      expect(r.videoImage, contains('poster.jpg'));
    });

    test('missing securedLink yields null, not a throw', () {
      final r = GetVideoResult.fromJson({'hls': false});
      expect(r.securedLink, isNull);
      expect(r.hls, isFalse);
    });
  });

  group('parseGetVideoBody', () {
    test('accepts a decoded Map', () {
      final r = parseGetVideoBody({
        'hls': true,
        'securedLink': 'https://x/master.m3u8',
      });
      expect(r.securedLink, contains('master.m3u8'));
    });

    // fireplayer serves the JSON body with a text/* content-type, so dio
    // hands it back as an undecoded String — decode it here rather than
    // rejecting the download.
    test('decodes a raw JSON string body', () {
      final r = parseGetVideoBody(
          '{"hls":true,"securedLink":"https://x/master.m3u8?md5=a"}');
      expect(r.hls, isTrue);
      expect(r.securedLink, contains('master.m3u8'));
    });

    test('throws on a body that is neither map nor JSON', () {
      expect(() => parseGetVideoBody('<html>blocked</html>'),
          throwsA(isA<FormatException>()));
    });
  });
}
