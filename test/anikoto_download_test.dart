import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

const _master =
    'https://fetch1.nexabloom.top/anime/aa/bb/master.m3u8';
const _sub = 'https://api.mugenstream.fun/proxy/fetch?url=x_eng.vtt';

Server _server({
  String embed = 'https://megaplay.buzz/stream/s-2/181751/sub?s=tcdn',
  String type = 'sub',
  List<StreamSource> sources = const [
    StreamSource(file: _master, type: 'hls')
  ],
  List<SubtitleTrack> subtitles = const [
    SubtitleTrack(url: _sub, lang: 'English')
  ],
  Map<String, String> headers = const {'Referer': 'https://megaplay.buzz/'},
}) =>
    Server(
      id: '$type-HD-1',
      serverId: embed,
      label: 'HD-1',
      type: type,
      sources: sources,
      subtitles: subtitles,
      headers: headers,
    );

HlsVariant _v(String? name, String? res, int bw) => HlsVariant(
    bandwidth: bw,
    resolution: res,
    name: name,
    uri: Uri.parse('https://h.example/$bw.m3u8'));

void main() {
  group('streamUrlAllowed', () {
    test('https on a public host is allowed', () {
      expect(streamUrlAllowed(Uri.parse(_master)), isTrue);
      expect(
          streamUrlAllowed(Uri.parse('https://nekotube.cc/a/seg-1.jpg?mod=1')),
          isTrue);
      expect(streamUrlAllowed(Uri.parse('https://104.26.5.46/x')), isTrue);
    });

    test('plain http, loopback, private and link-local are refused', () {
      for (final u in [
        'http://fetch1.nexabloom.top/master.m3u8',
        'https://localhost/x',
        'https://127.0.0.1/x',
        'https://127.1/x',
        'https://2130706433/x',
        'https://10.0.0.2/x',
        'https://172.16.4.1/x',
        'https://192.168.1.1/x',
        'https://100.64.0.1/x',
        'https://169.254.169.254/latest',
        'https://[::1]/x',
        'https://[fe80::1]/x',
        'https://[fd00::1]/x',
        'https://[::ffff:127.0.0.1]/x',
        'https://intranet/x',
        'file:///etc/passwd',
      ]) {
        expect(streamUrlAllowed(Uri.parse(u)), isFalse, reason: u);
      }
    });
  });

  group('anikotoHlsSource / anikotoServerDownloadable', () {
    test('the server\'s hls source is its master', () {
      expect(anikotoHlsSource(_server()), Uri.parse(_master));
      expect(anikotoServerDownloadable(_server()), isTrue);
    });

    test('no hls source, or one that is not https on the internet: none', () {
      expect(anikotoServerDownloadable(_server(sources: const [])), isFalse);
      expect(
          anikotoServerDownloadable(_server(sources: const [
            StreamSource(file: 'https://x.example/a.mp4', type: 'mp4')
          ])),
          isFalse);
      expect(
          anikotoServerDownloadable(_server(sources: const [
            StreamSource(file: 'http://x.example/master.m3u8', type: 'hls')
          ])),
          isFalse);
      expect(
          anikotoServerDownloadable(_server(sources: const [
            StreamSource(file: 'https://127.0.0.1/master.m3u8', type: 'hls')
          ])),
          isFalse);
    });
  });

  group('anikotoMediaHeaders', () {
    test('keeps the server Referer and adds a desktop user agent', () {
      final h = anikotoMediaHeaders(_server());
      expect(h['Referer'], 'https://megaplay.buzz/');
      expect(h['User-Agent'], fireplayerDesktopUa);
    });

    test('only Referer, Origin and User-Agent travel', () {
      final h = anikotoMediaHeaders(_server(headers: const {
        'referer': 'https://megaplay.buzz/',
        'Origin': 'https://megaplay.buzz',
        'User-Agent': 'UA',
        'Cookie': 'secret',
        'Host': 'evil',
      }));
      expect(h, {
        'Referer': 'https://megaplay.buzz/',
        'Origin': 'https://megaplay.buzz',
        'User-Agent': 'UA',
      });
    });

    test('no Referer from the API: the embed origin and a slash', () {
      final h = anikotoMediaHeaders(_server(headers: const {}));
      expect(h['Referer'], 'https://megaplay.buzz/');
    });
  });

  group('englishSubtitle', () {
    test('plain English over Forced and SDH, in any order', () {
      final t = englishSubtitle(const [
        SubtitleTrack(url: 'https://a.example/f.vtt', lang: 'English (Forced)'),
        SubtitleTrack(url: 'https://a.example/s.vtt', lang: 'English (SDH)'),
        SubtitleTrack(url: 'https://a.example/e.vtt', lang: 'English'),
        SubtitleTrack(url: 'https://a.example/t.vtt', lang: 'Thai'),
      ]);
      expect(t?.url, 'https://a.example/e.vtt');
    });

    test('a labelled English track counts ("English (HIDIVE English)")', () {
      final t = englishSubtitle(const [
        SubtitleTrack(
            url: 'https://a.example/h.vtt', lang: 'English (HIDIVE English)'),
      ]);
      expect(t?.url, 'https://a.example/h.vtt');
    });

    test('none without an English track, or with an unsafe URL', () {
      expect(
          englishSubtitle(const [
            SubtitleTrack(url: 'https://a.example/t.vtt', lang: 'Thai')
          ]),
          isNull);
      expect(
          englishSubtitle(const [
            SubtitleTrack(url: 'http://a.example/e.vtt', lang: 'English')
          ]),
          isNull);
    });
  });

  group('anikotoStreamOf', () {
    test('the server the download was started from, when still listed', () {
      final other = _server(
          embed: 'https://megaplay.buzz/stream/s-2/181751/sub',
          sources: const [
            StreamSource(
                file: 'https://fetch1.nexabloom.top/other/master.m3u8',
                type: 'hls')
          ]);
      final s = anikotoStreamOf([other, _server()],
          embedUrl: 'https://megaplay.buzz/stream/s-2/181751/sub?s=tcdn',
          wantSubtitles: true);
      expect(s.master, Uri.parse(_master));
      expect(s.subtitles, Uri.parse(_sub));
      expect(s.headers['Referer'], 'https://megaplay.buzz/');
    });

    test('else the first server with a direct stream', () {
      final s = anikotoStreamOf(
          [_server(embed: 'https://megaplay.buzz/x', sources: const []), _server()],
          embedUrl: 'https://megaplay.buzz/gone',
          wantSubtitles: true);
      expect(s.master, Uri.parse(_master));
    });

    test('a dub keeps no subtitles', () {
      final s = anikotoStreamOf([_server(type: 'dub')],
          embedUrl: '', wantSubtitles: false);
      expect(s.subtitles, isNull);
    });

    test('nothing downloadable is "not on this server", not a network error',
        () {
      expect(
          () => anikotoStreamOf([_server(sources: const [])],
              embedUrl: '', wantSubtitles: true),
          throwsA(isA<UnsupportedPlaylist>()));
      expect(() => anikotoStreamOf(const [], embedUrl: '', wantSubtitles: true),
          throwsA(isA<UnsupportedPlaylist>()));
    });
  });

  group('anikotoDownloadServer', () {
    EpisodeInfo info({List<Server> sub = const [], List<Server> dub = const []}) =>
        EpisodeInfo(
            status: true,
            subServers: sub,
            dubServers: dub,
            rawServers: const []);

    test('only the group asked for', () {
      final sub = _server();
      final dub = _server(type: 'dub');
      expect(anikotoDownloadServer(info(sub: [sub], dub: [dub]), dub: false),
          same(sub));
      expect(anikotoDownloadServer(info(sub: [sub], dub: [dub]), dub: true),
          same(dub));
      expect(anikotoDownloadServer(info(sub: [sub]), dub: true), isNull);
    });

    test('skips servers with no direct stream', () {
      final bare = _server(sources: const []);
      final good = _server();
      expect(anikotoDownloadServer(info(sub: [bare, good]), dub: false),
          same(good));
    });
  });

  group('anikotoDownloadNote', () {
    test('a Sub server with English says so', () {
      expect(anikotoDownloadNote(_server()), 'English subtitles included');
    });

    test('a Dub, or a Sub without English, says nothing', () {
      expect(anikotoDownloadNote(_server(type: 'dub')), isNull);
      expect(anikotoDownloadNote(_server(subtitles: const [])), isNull);
    });
  });

  group('audio', () {
    test('the group names the audio; the /watch type follows it', () {
      expect(anikotoAudioName('sub'), 'Sub');
      expect(anikotoAudioName('dub'), 'Dub');
      expect(anikotoWatchType('sub'), 'softsub');
      expect(anikotoWatchType('dub'), 'dub');
    });
  });

  group('variants', () {
    final variants = [
      _v('1080p', '1920x1080', 5500000),
      _v('720p', '1280x720', 2800000),
      _v('480p', '640x360', 800000),
    ];

    test('labels: NAME, else the height, else the bitrate', () {
      expect(variantLabel(variants[0]), '1080p');
      expect(variantLabel(_v(null, '1280x720', 1)), '720p');
      expect(variantLabel(_v(null, null, 800000)), '800 kbps');
    });

    test('the rung asked for when it is there', () {
      expect(pickVariantByLabel(variants, '720p'), same(variants[1]));
    });

    test('else the tallest not above it, never a quiet trade up', () {
      final two = [variants[0], variants[2]];
      expect(pickVariantByLabel(two, '720p'), same(variants[2]));
    });

    test('else the smallest', () {
      expect(pickVariantByLabel([variants[0], variants[1]], '360p'),
          same(variants[1]));
      expect(pickVariantByLabel(variants, ''), same(variants[2]));
    });
  });

  group('tsSyncOffset', () {
    List<int> ts(int packets, {int prefix = 0}) => [
          ...List.filled(prefix, 0x89),
          for (var p = 0; p < packets; p++) ...[0x47, ...List.filled(187, 0)],
        ];

    test('plain TS starts at 0', () {
      expect(tsSyncOffset(ts(10)), 0);
    });

    test('an image header in front is skipped', () {
      expect(tsSyncOffset(ts(10, prefix: 252)), 252);
    });

    test('a page of text is not video', () {
      // A block page answered with 200: a G here and there, never five
      // packets apart.
      final html = '<html><body>${'Go away, blocked. ' * 300}</body></html>';
      expect(tsSyncOffset(html.codeUnits), -1);
      expect(tsSyncOffset(const []), -1);
    });

    test('a short body counts only when it is whole packets', () {
      expect(tsSyncOffset(ts(2)), 0);
      expect(tsSyncOffset([...ts(2), 1, 2, 3]), -1);
    });
  });

  test('isWebVtt', () {
    expect(isWebVtt('WEBVTT\n\n00:01.000 --> 00:02.000\nHi'), isTrue);
    expect(isWebVtt('﻿WEBVTT\n'), isTrue);
    expect(isWebVtt('<html>'), isFalse);
    expect(isWebVtt(''), isFalse);
  });
}
