import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/cast/cast_rules.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/stream_proxy.dart';

Server _server({String serverId = '', List<StreamSource> sources = const []}) =>
    Server(
        id: 'x',
        serverId: serverId,
        label: 'HD-1',
        type: 'sub',
        sources: sources);

void main() {
  group('serverCastable', () {
    test('a direct HLS source can be cast', () {
      expect(
          serverCastable(_server(sources: const [
            StreamSource(file: 'https://h/master.m3u8', type: 'hls')
          ])),
          isTrue);
    });
    test('an embed with no direct stream cannot', () {
      expect(serverCastable(_server(serverId: 'https://example.com/e/abc')),
          isFalse);
    });
    test('an HLS entry without a file cannot', () {
      expect(
          serverCastable(
              _server(sources: const [StreamSource(file: '', type: 'hls')])),
          isFalse);
    });
  });

  group('castSubtitleIndex', () {
    const tracks = [
      SubtitleTrack(url: 'a', lang: 'Spanish'),
      SubtitleTrack(url: 'b', lang: 'English'),
    ];
    test('the last pick wins', () {
      expect(castSubtitleIndex(tracks, 'Spanish'), 0);
    });
    test('else English', () {
      expect(castSubtitleIndex(tracks, null), 1);
      expect(castSubtitleIndex(tracks, 'German'), 1);
    });
    test('off stays off, and no tracks is none', () {
      expect(castSubtitleIndex(tracks, 'off'), isNull);
      expect(castSubtitleIndex(const [], null), isNull);
    });
  });

  group('skipAt', () {
    const intro = SkipRange(30, 120);
    const outro = SkipRange(1300, 1380);
    test('inside the intro', () {
      final s = skipAt(const Duration(seconds: 40), intro, outro);
      expect(s?.kind, SkipKind.intro);
      expect(s?.to, 120);
    });
    test('inside the outro', () {
      expect(skipAt(const Duration(seconds: 1310), intro, outro)?.kind,
          SkipKind.outro);
    });
    test('outside both, or in the last second, nothing', () {
      expect(skipAt(const Duration(seconds: 10), intro, outro), isNull);
      expect(
          skipAt(const Duration(milliseconds: 119500), intro, outro), isNull);
      expect(skipAt(const Duration(seconds: 40), null, null), isNull);
    });
  });

  test('ProgressThrottle saves at most every 5 s', () {
    final t = ProgressThrottle();
    final t0 = DateTime(2026, 12, 20, 12);
    expect(t.shouldSave(t0), isTrue);
    expect(t.shouldSave(t0.add(const Duration(seconds: 2))), isFalse);
    expect(t.shouldSave(t0.add(const Duration(seconds: 5))), isTrue);
  });

  group('CastStatus.from', () {
    test('reads the TV report', () {
      final s = CastStatus.from({
        'player': 'playing',
        'idleReason': 'none',
        'contentId': 'http://x',
        'positionMs': 61000,
        'durationMs': 1440000,
        'rate': 1.25,
        'volume': 0.4,
        'tracks': [
          {'id': 1, 'type': 'text', 'name': 'English', 'lang': 'en'},
          {'id': 7, 'type': 'audio', 'name': '', 'lang': 'ja'},
        ],
        'active': [7],
      });
      expect(s.playing, isTrue);
      expect(s.position, const Duration(seconds: 61));
      expect(s.rate, 1.25);
      expect(s.textTracks.single.label, 'English');
      expect(s.audioTracks.single.label, 'JA');
      expect(s.active, [7]);
    });
    test('finished and failed', () {
      expect(
          CastStatus.from({'player': 'idle', 'idleReason': 'finished'})
              .finished,
          isTrue);
      expect(CastStatus.from({'player': 'idle', 'idleReason': 'error'}).failed,
          isTrue);
    });
    test('position never runs past the duration or below zero', () {
      expect(CastStatus.from({'positionMs': 9000, 'durationMs': 5000}).position,
          const Duration(seconds: 5));
      expect(CastStatus.from({'positionMs': -3}).position, Duration.zero);
    });
  });

  test('castClock', () {
    expect(castClock(const Duration(minutes: 3, seconds: 4)), '3:04');
    expect(
        castClock(const Duration(hours: 1, minutes: 2, seconds: 9)), '1:02:09');
  });

  group('LAN proxy', () {
    test('lanAddressOf picks the Wi-Fi private address', () {
      expect(
          lanAddressOf(const [
            ('rmnet_data0', '10.12.0.5'),
            ('tun0', '10.8.0.2'),
            ('wlan0', '192.168.1.23'),
          ]),
          '192.168.1.23');
      expect(lanAddressOf(const [('rmnet0', '100.64.1.1')]), isNull);
      expect(lanAddressOf(const [('wlan0', '8.8.8.8')]), isNull);
    });

    test('keepOnlyVariant keeps one variant and the audio renditions', () {
      const master = '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Hindi",URI="a.m3u8"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=854x480,AUDIO="a"\n'
          'v480.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720,AUDIO="a"\n'
          'v720.m3u8\n';
      final out = keepOnlyVariant(master, 1);
      expect(out, contains('v720.m3u8'));
      expect(out, isNot(contains('v480.m3u8')));
      expect(out, isNot(contains('854x480')));
      expect(out, contains('NAME="Hindi"'));
      expect(keepOnlyVariant(master, 5), master);
    });

    test('preferAudioRendition leaves only the picked language', () {
      const master = '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Japanese",LANGUAGE="ja",DEFAULT=YES,AUTOSELECT=YES,URI="ja.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Hindi",LANGUAGE="hi",DEFAULT=NO,URI="hi.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="English",URI="en.m3u8"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="a"\nv.m3u8\n';
      final out = preferAudioRendition(master, 'Hindi');
      final audio =
          out.split('\n').where((l) => l.contains('TYPE=AUDIO')).toList();
      expect(audio, hasLength(1), reason: 'the TV has nothing else to pick');
      expect(audio.single, contains('NAME="Hindi"'));
      expect(audio.single, contains('URI="hi.m3u8"'));
      expect(audio.single, contains('DEFAULT=YES'));
      expect(audio.single, contains('AUTOSELECT=YES'));
      expect(audio.single, isNot(contains('DEFAULT=NO')));
      expect(audio.single, isNot(endsWith(',')));
      expect(out, contains('TYPE=SUBTITLES'));
      expect(out, contains('AUDIO="a"\nv.m3u8'));
      expect(preferAudioRendition(master, 'German'), master);
    });

    test('preferAudioRendition keeps a group without that language', () {
      const master = '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="hi",NAME="Hindi",URI="h1.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="hi",NAME="English",URI="e1.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="lo",NAME="English",URI="e2.m3u8"\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="x",NAME="Tamil",URI="t.m3u8"\n';
      final out = preferAudioRendition(master, 'English');
      expect(out, isNot(contains('h1.m3u8')));
      expect(out, contains('e1.m3u8'));
      expect(out, contains('e2.m3u8'));
      expect(out, contains('t.m3u8'));
    });

    test('castMediaType names disguised segments and subtitles', () {
      expect(
          StreamProxy.castMediaType(
              Uri.parse('https://cdn/seg1.js'), 'application/javascript', [
            [0x47, 0x40, 0x11]
          ]),
          'video/mp2t');
      expect(
          StreamProxy.castMediaType(
              Uri.parse('https://cdn/seg1.css'), 'text/css', const []),
          'video/mp2t');
      expect(
          StreamProxy.castMediaType(
              Uri.parse('https://s/en.vtt'), 'text/plain', const []),
          startsWith('text/vtt'));
      expect(
          StreamProxy.castMediaType(
              Uri.parse('https://s/seg.mp4'), 'video/mp4', [
            [0, 0, 0, 0x20]
          ]),
          'video/mp4');
    });

    test('a cast proxy answers CORS and serves a TS segment as video/mp2t',
        () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((r) {
        r.response.headers.contentType = ContentType('text', 'css');
        r.response.add([0x47, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
        r.response.close();
      });
      // Bound on loopback for the test; the LAN mode is the same code path.
      final proxy = await StreamProxy.start(const {}, lanAddress: '127.0.0.1');
      final client = HttpClient();
      try {
        final url = proxy
            .urlFor(Uri.parse('http://127.0.0.1:${upstream.port}/seg-000.css'));
        final pre = await (await client.openUrl('OPTIONS', url)).close();
        expect(pre.statusCode, HttpStatus.noContent);
        expect(pre.headers.value('access-control-allow-origin'), '*');
        await pre.drain<void>();

        final res = await (await client.getUrl(url)).close();
        expect(res.statusCode, 200);
        expect(res.headers.value('access-control-allow-origin'), '*');
        expect(res.headers.contentType?.mimeType, 'video/mp2t');
        final body = await res.fold<List<int>>([], (a, b) => a..addAll(b));
        expect(body.first, 0x47);

        // A wrong token is refused.
        final bad = url.replace(pathSegments: ['nope', 's']);
        final refused = await (await client.getUrl(bad)).close();
        expect(refused.statusCode, HttpStatus.notFound);
        await refused.drain<void>();
      } finally {
        client.close(force: true);
        await proxy.close();
        await upstream.close(force: true);
      }
    });

    test('a variant URL serves the filtered master', () async {
      const master = '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360\nlow.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1280x720\nhigh.m3u8\n';
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((r) {
        r.response.headers.contentType =
            ContentType('application', 'vnd.apple.mpegurl');
        r.response.write(master);
        r.response.close();
      });
      final proxy = await StreamProxy.start(const {}, lanAddress: '127.0.0.1');
      final client = HttpClient();
      try {
        final url = proxy.urlFor(
            Uri.parse('http://127.0.0.1:${upstream.port}/master.m3u8'),
            variant: 0);
        final res = await (await client.getUrl(url)).close();
        final text = await res.transform(utf8.decoder).join();
        expect(text, contains('640x360'));
        expect(text, isNot(contains('1280x720')));
      } finally {
        client.close(force: true);
        await proxy.close();
        await upstream.close(force: true);
      }
    });
  });

  group('casting outside the watch page', () {
    final t0 = DateTime(2026, 12, 20, 15);
    final last = LastCast(
      episodeKey: 'https://x/episode/solo-leveling-1x5',
      series: 'Solo Leveling',
      episodeLabel: 'E5',
      poster: 'p.jpg',
      position: const Duration(minutes: 7, seconds: 11),
      duration: const Duration(minutes: 23, seconds: 40),
      savedAt: t0,
      nextPath: '/episode/solo-leveling-1x6',
      nextLabel: 'E6',
    );

    test('the last cast survives a round trip through storage', () {
      final back = LastCast.tryFrom(last.toJson())!;
      expect(back.episodeKey, last.episodeKey);
      expect(back.position, last.position);
      expect(back.duration, last.duration);
      expect(back.savedAt, t0);
      expect(back.nextPath, '/episode/solo-leveling-1x6');
      expect(back.nextLabel, 'E6');
    });

    test('a broken stored value is no last cast', () {
      expect(LastCast.tryFrom(null), isNull);
      expect(LastCast.tryFrom({'key': '', 'at': 1}), isNull);
      expect(LastCast.tryFrom({'key': 'k'}), isNull);
      expect(LastCast.tryFrom({'key': 'k', 'at': 1, 'pos': 'x'})!.position,
          Duration.zero);
    });

    test('it is offered for 6 hours', () {
      expect(last.freshAt(t0.add(const Duration(hours: 5))), isTrue);
      expect(last.freshAt(t0.add(const Duration(hours: 6))), isFalse);
    });

    test('a new position keeps the episode and its next', () {
      final later = last.at(
          const Duration(minutes: 9), Duration.zero, t0.add(kCastMemory));
      expect(later.position, const Duration(minutes: 9));
      expect(later.duration, last.duration);
      expect(later.nextLabel, 'E6');
    });

    test('a paid cast ad counts for 6 hours', () {
      final now = t0.millisecondsSinceEpoch;
      final kept = freshCastPaid({
        'new': now - const Duration(hours: 1).inMilliseconds,
        'old': now - const Duration(hours: 7).inMilliseconds,
        3: now,
        'bad': 'x',
      }, t0);
      expect(kept.keys, ['new']);
    });

    test('clock labels', () {
      expect(castClock(const Duration(minutes: 7, seconds: 11)), '7:11');
      expect(castClock(const Duration(hours: 1, minutes: 2, seconds: 5)),
          '1:02:05');
    });
  });
}
