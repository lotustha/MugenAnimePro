import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/stream_proxy.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

// Phone, 2026-12-03: "Switch to native player" on a Hindi episode started
// ExoPlayer, which got "Response code: 403" on a playlist 4.6 s later. The
// stream link is signed for the requester's IP, IPv4 and IPv6 counting as two
// requesters, and the lookup (Dart) and the media (ExoPlayer) left the phone
// over different families. Through this proxy Dart makes every request.

const _embed = 'https://ravok.buzz/video/8757150decbd89b0f5442ca3db4d0e0e';

// Shape of the live master: root-relative URIs with no extension.
const _master = '''#EXTM3U
#EXT-X-VERSION:3
## [ FirePlayer ] by Neron (c) 2018~ | firevideoplayer.com ##
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="jpn",NAME="Japanese",DEFAULT=NO,AUTOSELECT=YES,URI="/hls/JPNAUDIO"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="hin",NAME="Hindi",DEFAULT=NO,AUTOSELECT=YES,URI="/hls/HINAUDIO"
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=800000,RESOLUTION=854x480,NAME="480p",CODECS="avc1.4D401E,mp4a.40.2",AUDIO="audio"
/hls/VID480
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1500000,RESOLUTION=1280x720,NAME="720p",CODECS="avc1.64001F,mp4a.40.2",AUDIO="audio"
/hls/VID720
#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=90000,RESOLUTION=1280x720,URI="/hls/IFRAME720"
''';

final _segment =
    Uint8List.fromList(List<int>.generate(100, (i) => (i * 7 + 3) % 256));

/// One request the fake stream host received.
typedef _Seen = ({String method, String path, HttpHeaders headers});

/// Answer of one request made the way a player would.
typedef _Answer = ({int status, HttpHeaders headers, Uint8List body});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The binding answers every HttpClient with 400; these tests talk to real
  // loopback servers.
  HttpOverrides.global = null;

  final mediaHeaders = fireplayerMediaHeaders(_embed);

  late HttpServer origin; // the embed host
  late HttpServer cdn; // "another host" the variant playlists point at
  late List<_Seen> seen;
  late StreamProxy proxy;
  late HttpClient player;

  /// Completes when the origin's endless response was cut off by its reader.
  late Completer<void> endlessCut;
  var stopEndless = false;

  Uri originUrl(String path) =>
      Uri.parse('http://127.0.0.1:${origin.port}$path');
  // A second host name for the same machine.
  Uri cdnUrl(String path) => Uri.parse('http://localhost:${cdn.port}$path');

  String variant() => '#EXTM3U\n'
      '#EXT-X-TARGETDURATION:10\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x00\n'
      '#EXT-X-MAP:URI="${cdnUrl('/seg/init.mp4')}"\n'
      '#EXTINF:10,\n'
      '${cdnUrl('/seg/1.ts?sig=a%2Fb&e=1')}\n'
      '#EXTINF:10,\n'
      'relative/2.ts\n'
      '#EXT-X-ENDLIST\n';

  Future<void> serve(HttpRequest request) async {
    seen.add((
      method: request.method,
      path: request.uri.toString(),
      headers: request.headers
    ));
    final response = request.response;
    final path = request.uri.path;
    if (path == '/hls/master') {
      response.headers.contentType =
          ContentType.parse('application/vnd.apple.mpegurl');
      response.write(_master);
    } else if (path == '/hls/VID720') {
      // Told apart by its first line, not by its type.
      response.headers.contentType = ContentType.text;
      response.write(variant());
    } else if (path.startsWith('/hls/')) {
      // Any other rendition: a playlist with nothing in it.
      response.headers.contentType =
          ContentType.parse('application/vnd.apple.mpegurl');
      response.write('#EXTM3U\n#EXT-X-ENDLIST\n');
    } else if (path == '/seg/1.ts') {
      response.headers
        ..contentType = ContentType.parse('video/mp2t')
        ..set(HttpHeaders.acceptRangesHeader, 'bytes');
      final range = request.headers.value(HttpHeaders.rangeHeader);
      final match = range == null
          ? null
          : RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
      if (match == null) {
        response.contentLength = _segment.length;
        if (request.method != 'HEAD') response.add(_segment);
      } else {
        final from = int.parse(match[1]!);
        final to = int.parse(match[2]!);
        response
          ..statusCode = HttpStatus.partialContent
          ..contentLength = to - from + 1
          ..headers.set(HttpHeaders.contentRangeHeader,
              'bytes $from-$to/${_segment.length}')
          ..add(_segment.sublist(from, to + 1));
      }
    } else if (path == '/forbidden') {
      response
        ..statusCode = HttpStatus.forbidden
        ..headers.contentType = ContentType.text
        ..write('signed for another address');
    } else if (path == '/truncated') {
      // Promises 1000 bytes, sends 100, and drops the connection.
      response
        ..headers.contentType = ContentType.parse('video/mp2t')
        ..contentLength = 1000
        ..persistentConnection = false;
      final socket = await response.detachSocket();
      socket.add(Uint8List(100));
      await socket.flush();
      socket.destroy();
      return;
    } else if (path == '/stalled') {
      // A sized TS segment whose host sends a first stretch and then goes
      // quiet, as a slow CDN does, until the test ends.
      response
        ..headers.contentType = ContentType.parse('video/mp2t')
        ..contentLength = 1 << 20
        ..persistentConnection = false;
      final socket = await response.detachSocket();
      socket.add(Uint8List.fromList(
          List<int>.generate(64 * 1024, (i) => i % 188 == 0 ? 0x47 : 0)));
      await socket.flush();
      while (!stopEndless) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      socket.destroy();
      return;
    } else if (path == '/endless') {
      // A segment that never ends, written on the bare socket: an
      // HttpResponse swallows the write error that says the reader is gone.
      response
        ..headers.contentType = ContentType.parse('video/mp2t')
        ..headers.chunkedTransferEncoding = false
        ..persistentConnection = false;
      final socket = await response.detachSocket();
      final chunk = Uint8List(16 * 1024);
      try {
        while (!stopEndless) {
          socket.add(chunk);
          await socket.flush();
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      } catch (_) {
        // The reader closed the connection.
        if (!endlessCut.isCompleted) endlessCut.complete();
      }
      socket.destroy();
      return;
    } else {
      response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }

  setUp(() async {
    seen = [];
    endlessCut = Completer<void>();
    stopEndless = false;
    origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    void listen(HttpServer s) => s.listen((r) {
          serve(r).catchError((_) {});
        });
    listen(origin);
    listen(cdn);
    proxy = await StreamProxy.start(mediaHeaders);
    player = HttpClient();
  });

  tearDown(() async {
    stopEndless = true;
    player.close(force: true);
    await proxy.close();
    await origin.close(force: true);
    await cdn.close(force: true);
  });

  Future<_Answer> ask(Uri url,
      {String method = 'GET', Map<String, String> headers = const {}}) async {
    final request = await player.openUrl(method, url);
    headers.forEach(request.headers.set);
    final response = await request.close();
    final body = BytesBuilder(copy: false);
    await response.forEach(body.add);
    return (
      status: response.statusCode,
      headers: response.headers,
      body: body.takeBytes()
    );
  }

  /// Every URI of [playlist]: the bare lines and the `URI="..."` attributes.
  List<Uri> urisOf(String playlist) => [
        for (final line in const LineSplitter().convert(playlist))
          if (line.startsWith('#'))
            ...RegExp(r'URI="([^"]*)"')
                .allMatches(line)
                .map((m) => Uri.parse(m[1]!))
          else if (line.trim().isNotEmpty)
            Uri.parse(line.trim()),
      ];

  bool isProxied(Uri uri) =>
      uri.scheme == 'http' && uri.host == '127.0.0.1' && uri.port == proxy.port;

  void expectMediaHeaders(_Seen request) {
    expect(request.headers.value('user-agent'), fireplayerDesktopUa);
    expect(request.headers.value('referer'), 'https://ravok.buzz/');
    // Not the ajax set, which the host answers 403 to.
    expect(request.headers.value('origin'), isNull);
    expect(request.headers.value('x-requested-with'), isNull);
  }

  group('rewritePlaylist', () {
    Uri mark(Uri upstream) => Uri.parse('http://127.0.0.1:9/t/s?u=$upstream');
    final base = Uri.parse('https://ravok.buzz/hls/abc/master?x=1');

    test('bare lines and every URI attribute, resolved against the playlist',
        () {
      final out = rewritePlaylist(
          '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=AUDIO,NAME="Hindi",URI="/hls/HIN"\n'
          '#EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x1\n'
          '#EXT-X-MAP:URI="https://cdn.example/init.mp4",BYTERANGE="10@0"\n'
          '#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=1,URI="../i/frames"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2\n'
          '/hls/VID\n'
          '#EXTINF:10,\n'
          'seg/1.ts\n'
          'https://other.example/seg/2.ts?sig=q\n',
          base,
          mark);
      expect(out.split('\n'), [
        '#EXTM3U',
        '#EXT-X-MEDIA:TYPE=AUDIO,NAME="Hindi",URI="http://127.0.0.1:9/t/s?u=https://ravok.buzz/hls/HIN"',
        '#EXT-X-KEY:METHOD=AES-128,URI="http://127.0.0.1:9/t/s?u=https://ravok.buzz/hls/abc/key.bin",IV=0x1',
        '#EXT-X-MAP:URI="http://127.0.0.1:9/t/s?u=https://cdn.example/init.mp4",BYTERANGE="10@0"',
        '#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=1,URI="http://127.0.0.1:9/t/s?u=https://ravok.buzz/hls/i/frames"',
        '#EXT-X-STREAM-INF:BANDWIDTH=2',
        'http://127.0.0.1:9/t/s?u=https://ravok.buzz/hls/VID',
        '#EXTINF:10,',
        'http://127.0.0.1:9/t/s?u=https://ravok.buzz/hls/abc/seg/1.ts',
        'http://127.0.0.1:9/t/s?u=https://other.example/seg/2.ts?sig=q',
        '',
      ]);
    });

    test('comments, blank lines and line endings stay as written', () {
      const text = '#EXTM3U\r\n'
          '## [ FirePlayer ] URI is mentioned here ##\r\n'
          '\r\n'
          '#EXTINF:4,\r\n'
          'a.ts\r\n';
      expect(
          rewritePlaylist(text, base, mark),
          '#EXTM3U\r\n'
          '## [ FirePlayer ] URI is mentioned here ##\r\n'
          '\r\n'
          '#EXTINF:4,\r\n'
          'http://127.0.0.1:9/t/s?u=https://ravok.buzz/hls/abc/a.ts\r\n');
    });

    test('what is not fetched over http stays as written', () {
      const text = '#EXTM3U\n'
          '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://key-id"\n'
          '#EXT-X-SESSION-KEY:METHOD=AES-128,URI="data:text/plain;base64,AAAA"\n';
      expect(rewritePlaylist(text, base, mark), text);
    });
  });

  group('playlists', () {
    test('the master comes back with every URI through the proxy', () async {
      final answer = await ask(proxy.urlFor(originUrl('/hls/master')));

      expect(answer.status, 200);
      expect(answer.headers.contentType!.mimeType,
          'application/vnd.apple.mpegurl');
      final text = utf8.decode(answer.body);
      expect(answer.headers.contentLength, answer.body.length);
      // Nothing but the URIs changed.
      expect(text.split('\n').length, _master.split('\n').length);
      expect(text, contains('NAME="Hindi"'));
      expect(text, contains('## [ FirePlayer ] by Neron'));

      final uris = urisOf(text);
      expect(uris, hasLength(5));
      expect(uris.every(isProxied), isTrue, reason: text);
      expect(uris, [
        for (final path in [
          '/hls/JPNAUDIO',
          '/hls/HINAUDIO',
          '/hls/VID480',
          '/hls/VID720',
          '/hls/IFRAME720',
        ])
          proxy.urlFor(originUrl(path)),
      ]);
      expectMediaHeaders(seen.single);
    });

    test(
        'each rewritten URL fetches its own upstream path, with the media '
        'headers and none of the player\'s', () async {
      final master = await ask(proxy.urlFor(originUrl('/hls/master')));
      seen.clear();

      for (final uri in urisOf(utf8.decode(master.body))) {
        await ask(uri, headers: {
          'User-Agent': 'ExoPlayer',
          'Referer': 'http://127.0.0.1/',
          'X-Player': 'yes',
        });
      }

      expect(seen.map((s) => s.path), [
        '/hls/JPNAUDIO',
        '/hls/HINAUDIO',
        '/hls/VID480',
        '/hls/VID720',
        '/hls/IFRAME720',
      ]);
      for (final request in seen) {
        expectMediaHeaders(request);
        expect(request.headers.value('x-player'), isNull);
      }
    });

    test(
        'a playlist served as plain text is known by its first line: its '
        'key, map and segments on another host are rewritten too', () async {
      final answer = await ask(proxy.urlFor(originUrl('/hls/VID720')));

      expect(answer.status, 200);
      expect(answer.headers.contentType!.mimeType,
          'application/vnd.apple.mpegurl');
      final uris = urisOf(utf8.decode(answer.body));
      expect(uris, [
        proxy.urlFor(originUrl('/hls/key.bin')),
        proxy.urlFor(cdnUrl('/seg/init.mp4')),
        proxy.urlFor(cdnUrl('/seg/1.ts?sig=a%2Fb&e=1')),
        proxy.urlFor(originUrl('/hls/relative/2.ts')),
      ]);

      // The other host is asked with the same headers, query intact.
      seen.clear();
      final segment = await ask(uris[2]);
      expect(segment.body, _segment);
      expect(seen.single.path, '/seg/1.ts?sig=a%2Fb&e=1');
      expect(seen.single.headers.value('host'), 'localhost:${cdn.port}');
      expectMediaHeaders(seen.single);
    });
  });

  group('media', () {
    test('a segment is passed through byte for byte', () async {
      final answer = await ask(proxy.urlFor(cdnUrl('/seg/1.ts')));

      expect(answer.status, 200);
      expect(answer.body, _segment);
      expect(answer.headers.contentType!.mimeType, 'video/mp2t');
      expect(answer.headers.contentLength, _segment.length);
      expect(answer.headers.value('accept-ranges'), 'bytes');
      expect(seen.single.headers.value('range'), isNull);
    });

    test('a Range is forwarded: 206 with its Content-Range', () async {
      final answer = await ask(proxy.urlFor(cdnUrl('/seg/1.ts')),
          headers: {'Range': 'bytes=10-19'});

      expect(seen.single.headers.value('range'), 'bytes=10-19');
      expect(answer.status, 206);
      expect(answer.body, _segment.sublist(10, 20));
      expect(answer.headers.value('content-range'), 'bytes 10-19/100');
      expect(answer.headers.contentLength, 10);
    });

    test('HEAD answers the headers without a body', () async {
      final answer =
          await ask(proxy.urlFor(cdnUrl('/seg/1.ts')), method: 'HEAD');

      expect(seen.single.method, 'HEAD');
      expect(answer.status, 200);
      expect(answer.body, isEmpty);
      expect(answer.headers.contentType!.mimeType, 'video/mp2t');
    });

    test(
        'an upstream that breaks off mid-segment ends the request at once, '
        'short', () async {
      // Not a full answer, and not a wait for the player's own read timeout.
      await expectLater(
          ask(proxy.urlFor(originUrl('/truncated')))
              .timeout(const Duration(seconds: 5)),
          throwsA(isA<HttpException>()));
    });

    test('the player closing mid-segment cancels the upstream read', () async {
      final request = await player.getUrl(proxy.urlFor(originUrl('/endless')));
      final response = await request.close();
      expect(response.statusCode, 200);

      // Takes the first bytes, then goes away as a seek does.
      final got = Completer<void>();
      final sub = response.listen((_) {
        if (!got.isCompleted) got.complete();
      }, onError: (_) {});
      await got.future;
      expect(endlessCut.isCompleted, isFalse);
      await sub.cancel();
      player.close(force: true);

      await endlessCut.future.timeout(const Duration(seconds: 10));
    });
  });

  group('refusals', () {
    test('a wrong token is 404, and the upstream is never asked', () async {
      final good = proxy.urlFor(originUrl('/seg/1.ts'));
      final segments = [...good.pathSegments];
      segments[0] = 'A' * segments[0].length;

      for (final url in [
        good.replace(pathSegments: segments),
        good.replace(path: '/'),
        good.replace(path: '/${good.pathSegments.first}'),
        good.replace(path: '${good.path}/more'),
        Uri.parse('http://127.0.0.1:${proxy.port}/s?${good.query}'),
      ]) {
        expect((await ask(url)).status, 404, reason: '$url');
      }
      expect(seen, isEmpty);
    });

    test('the token is long and different for every proxy', () async {
      final other = await StreamProxy.start(mediaHeaders);
      addTearDown(other.close);
      final a = proxy.urlFor(originUrl('/x')).pathSegments.first;
      final b = other.urlFor(originUrl('/x')).pathSegments.first;
      expect(a.length, greaterThanOrEqualTo(32));
      expect(a, isNot(b));
    });

    test('no upstream, or one that is not http: 404', () async {
      final good = proxy.urlFor(originUrl('/seg/1.ts'));
      String encode(String s) =>
          base64Url.encode(utf8.encode(s)).replaceAll('=', '');

      for (final query in [
        <String, String>{},
        {'u': '***'},
        {'u': encode('file:///etc/hosts')},
        {'u': encode('/seg/1.ts')},
      ]) {
        final url = good.replace(queryParameters: query);
        expect((await ask(url)).status, 404, reason: '$url');
      }
      expect(seen, isEmpty);
    });

    test('only GET and HEAD', () async {
      final answer =
          await ask(proxy.urlFor(originUrl('/seg/1.ts')), method: 'POST');
      expect(answer.status, 405);
      expect(seen, isEmpty);
    });

    test('an upstream 403 is passed on as 403', () async {
      final answer = await ask(proxy.urlFor(originUrl('/forbidden')));
      expect(answer.status, 403);
      expect(utf8.decode(answer.body), 'signed for another address');
    });

    test('an upstream 404 is passed on as 404', () async {
      final answer = await ask(proxy.urlFor(originUrl('/gone')));
      expect(answer.status, 404);
      expect(seen.single.path, '/gone');
    });

    test('an upstream that cannot be reached is 502', () async {
      final dead = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = dead.port;
      await dead.close(force: true);

      final answer =
          await ask(proxy.urlFor(Uri.parse('http://127.0.0.1:$port/x')));
      expect(answer.status, 502);
    });
  });

  group('close', () {
    test('twice is fine, and nothing answers afterwards', () async {
      final url = proxy.urlFor(cdnUrl('/seg/1.ts'));
      expect((await ask(url)).status, 200);

      await proxy.close();
      await proxy.close();

      // A new client: the old one may still hold the connection it used.
      player.close(force: true);
      player = HttpClient();
      await expectLater(ask(url), throwsA(isA<SocketException>()));
    });

    // Crashlytics 2ea9f0e5 (4.6k users, 14.11.4+): leaving the player while a
    // segment is mid-flight closed the upstream client, and the
    // "Connection closed while receiving data" it raised on that read was
    // never handled, so every exit from a playing episode reported an error.
    {
      for (final path in ['/endless', '/stalled']) {
        for (final reading in [true, false]) {
          test(
              'mid-segment raises no stray error ($path, '
              'player ${reading ? 'reading' : 'paused'})', () async {
            final p = proxy;
            final stray = <Object>[];
            await runZonedGuarded(() async {
              final request = await player.getUrl(p.urlFor(originUrl(path)));
              final response = await request.close();
              final got = Completer<void>();
              late StreamSubscription<List<int>> sub;
              sub = response.listen((_) {
                if (!got.isCompleted) got.complete();
                // A full buffer: ExoPlayer stops reading.
                if (!reading) sub.pause();
              }, onError: (_) {});
              await got.future;

              await p.close();
              await Future<void>.delayed(const Duration(milliseconds: 300));
            }, (e, _) => stray.add(e));
            expect(stray, isEmpty);
          });
        }
      }
    }
  });

  // The fixed-quality path fetches the master itself and hands ExoPlayer a
  // one-variant copy inline. Under the proxy that fetch goes to the local
  // URL, so the copy can only name proxy URLs.
  group('the native player on a proxied plan', () {
    late FakeVideoPlatform platform;

    setUp(() {
      afterNextFrame = (action) => action();
      platform = FakeVideoPlatform()
        ..autoInitDuration = const Duration(seconds: 1400);
      VideoPlayerPlatform.instance = platform;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
    });

    tearDown(() => debugDefaultTargetPlatformOverride = null);

    NativePlaybackController build(NativePlan plan, {String? quality}) =>
        NativePlaybackController(
          plan: plan,
          host: NativePlaybackHost(
            updateWatchProgress: (f, {positionSeconds}) {},
            onPlaybackStateChanged: (_) {},
            onEpisodeFinished: () {},
            autoSkip: () => false,
            noteAutoSkipped: (_) {},
            onFailed: () => fail('the stream must not fall back'),
          ),
          prefs: NativePlayerPrefs(quality: quality ?? kQualityAuto),
        );

    test(
        'plays a 127.0.0.1 URL with no headers, and its own fetch of the '
        'master reaches the host with the media headers', () async {
      final plan = NativePlan(
          originUrl('/hls/master').toString(), mediaHeaders, const [],
          viaProxy: true);
      final c = build(plan);
      await c.start();
      // The quality list comes from the player's own fetch of the master.
      for (var i = 0; i < 100 && c.qualities.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final source = platform.created.single;
      final played = Uri.parse(source.uri!);
      expect(played.host, '127.0.0.1');
      expect(played.scheme, 'http');
      expect(played.port, isNot(origin.port));
      expect(source.httpHeaders, isEmpty);
      expect(c.qualities, ['Auto', '720p', '480p']);
      expect(seen.map((s) => s.path), ['/hls/master']);
      expectMediaHeaders(seen.single);

      // A chosen quality: a one-variant master that names only the proxy.
      await c.selectQuality('720p');
      final inline = Uri.parse(platform.created.last.uri!);
      expect(inline.scheme, 'data');
      expect(platform.created.last.httpHeaders, isEmpty);
      final cut = HlsMaster.parse(inline.data!.contentAsString(),
          Uri.parse('https://elsewhere.invalid/'));
      final named = [cut.variants.single.uri, ...cut.audios.map((a) => a.uri)];
      expect(named, hasLength(3));
      expect(named.every((u) => u.host == '127.0.0.1' && u.port == played.port),
          isTrue,
          reason: '$named');

      // ...and each of them reaches its upstream path.
      seen.clear();
      for (final uri in named) {
        expect((await ask(uri)).status, 200);
      }
      expect(seen.map((s) => s.path),
          ['/hls/VID720', '/hls/JPNAUDIO', '/hls/HINAUDIO']);

      // Released: its proxy is gone.
      await c.dispose();
      player.close(force: true);
      player = HttpClient();
      await expectLater(ask(played), throwsA(isA<SocketException>()));
    });

    test('a remembered quality starts on a one-variant master of proxy URLs',
        () async {
      final plan = NativePlan(
          originUrl('/hls/master').toString(), mediaHeaders, const [],
          viaProxy: true);
      final c = build(plan, quality: '480p');
      addTearDown(c.dispose);
      await c.start();

      expect(c.quality.value, '480p');
      final inline = Uri.parse(platform.created.single.uri!);
      expect(inline.scheme, 'data');
      final cut = HlsMaster.parse(inline.data!.contentAsString(),
          Uri.parse('https://elsewhere.invalid/'));
      expect(cut.variants.single.uri.host, '127.0.0.1');
      expect(cut.variants.single.resolution, '854x480');
      expect(cut.audios.map((a) => a.uri.host), ['127.0.0.1', '127.0.0.1']);
    });
  });
}
