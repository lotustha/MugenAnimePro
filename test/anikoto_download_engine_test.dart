import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

const _episodeId = r'black-clover-season-2$ep=1$id=8839';
const _embed = 'https://megaplay.buzz/stream/s-2/181751/sub?s=tcdn';
const _masterUrl = 'https://fetch1.nexabloom.top/anime/aa/bb/master.m3u8';
const _subUrl = 'https://api.mugenstream.fun/proxy/fetch?url=track_0_eng.vtt';
const _vtt = 'WEBVTT\n\n00:02.160 --> 00:06.860\nThe fourth leaf\n';

const _masterText = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=5500000,RESOLUTION=1920x1080,NAME="1080p"
index-f1.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720,NAME="720p"
index-f2.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,NAME="480p"
index-f3.m3u8
''';

List<int> _ts([int packets = 6]) => [
      for (var p = 0; p < packets; p++) ...[0x47, p, ...List.filled(186, 0)],
    ];

/// The CDN and the subtitle proxy, as probed on 2026-12-14: 403 without the
/// megaplay Referer; disguised segment names with ?mod=1.
class _Cdn implements HttpClientAdapter {
  _Cdn({this.segments = 3});

  final int segments;
  String master = _masterText;
  final requests = <RequestOptions>[];

  /// Overrides per path, checked first.
  final bodies = <String, List<int>>{};
  final statuses = <String, int>{};

  /// A path answering 403 this many times before it behaves.
  final forbidOnce = <String>{};
  int subtitleStatus = 200;
  Completer<void>? subtitleHang;
  Duration segmentDelay = Duration.zero;
  int inFlight = 0;
  int maxInFlight = 0;

  String _media(String rung) {
    final b = StringBuffer('#EXTM3U\n#EXT-X-TARGETDURATION:4\n'
        '#EXT-X-PLAYLIST-TYPE:VOD\n');
    const ext = ['ico', 'jpg', 'html', 'js', 'css', 'png'];
    for (var i = 0; i < segments; i++) {
      b.write('#EXTINF:4.004000,\nhttps://nekotube.cc/anime/aa/bb/'
          'seg-$rung-${i.toString().padLeft(5, '0')}.${ext[i % ext.length]}'
          '?mod=1\n');
    }
    b.write('#EXT-X-ENDLIST\n');
    return b.toString();
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final uri = options.uri;
    final path = uri.path;
    if (forbidOnce.remove(path) ||
        options.headers['Referer'] != 'https://megaplay.buzz/') {
      return ResponseBody.fromString('forbidden', 403);
    }
    final status = statuses[path];
    if (status != null) return ResponseBody.fromString('', status);
    final body = bodies[path];
    if (body != null) return ResponseBody.fromBytes(body, 200);
    if (uri.host == 'api.mugenstream.fun') {
      final hang = subtitleHang;
      if (hang != null) await hang.future;
      return ResponseBody.fromString(
          subtitleStatus == 200 ? _vtt : '', subtitleStatus);
    }
    if (path.endsWith('master.m3u8')) {
      return ResponseBody.fromString(master, 200);
    }
    final rung = RegExp(r'index-(f\d)\.m3u8$').firstMatch(path);
    if (rung != null) return ResponseBody.fromString(_media(rung[1]!), 200);
    if (uri.host == 'nekotube.cc' && uri.queryParameters['mod'] == '1') {
      inFlight++;
      if (inFlight > maxInFlight) maxInFlight = inFlight;
      await Future<void>.delayed(segmentDelay);
      inFlight--;
      return ResponseBody.fromBytes(_ts(), 200, headers: {
        Headers.contentTypeHeader: ['text/vnd.trolltech.linguist'],
      });
    }
    return ResponseBody.fromString('not found', 404);
  }

  @override
  void close({bool force = false}) {}

  Iterable<RequestOptions> get segmentRequests =>
      requests.where((r) => r.uri.host == 'nekotube.cc');
}

Server _server({String type = 'sub', String embed = _embed}) => Server(
      id: '$type-HD-1',
      serverId: embed,
      label: 'HD-1',
      type: type,
      sources: const [StreamSource(file: _masterUrl, type: 'hls')],
      subtitles: const [
        SubtitleTrack(url: _subUrl, lang: 'English'),
        SubtitleTrack(
            url: 'https://api.mugenstream.fun/proxy/fetch?url=t.vtt',
            lang: 'Thai'),
      ],
      headers: const {'Referer': 'https://megaplay.buzz/'},
    );

DownloadItem _item(String key, {String resolution = '720p'}) => DownloadItem(
      key: key,
      animeTitle: 'Black Clover Season 2',
      animeDetailUrl: 'black-clover-season-2',
      posterUrl: '',
      episodeTitle: 'Episode 1',
      episodeLink: _episodeId,
      season: null,
      episodeNumber: 1,
      resolution: resolution,
      audioName: 'Sub',
      audioLang: '',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: DownloadStatus.queued,
      createdAt: DateTime(2026, 12, 14),
    );

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final sep = Platform.pathSeparator;
  final docs = Directory('${Directory.systemTemp.path}${sep}dl_anikoto_test');
  final downloads = Directory('${docs.path}${sep}downloads');

  void clearDownloads() {
    if (downloads.existsSync()) downloads.deleteSync(recursive: true);
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    docs.createSync(recursive: true);
    clearDownloads();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => docs.path);
    await GetStorage.init();
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    clearDownloads();
  });

  setUp(clearDownloads);

  /// A service on [cdn] whose `/watch` answers [servers]; the calls made to
  /// it land in [watchCalls].
  ({DownloadService service, List<String> watchCalls}) build(_Cdn cdn,
      {List<Server>? servers}) {
    final calls = <String>[];
    final service = DownloadService(dio: Dio()..httpClientAdapter = cdn)
      ..anikotoWatch = (episodeId, type) async {
        calls.add('$episodeId|$type');
        return servers ?? [_server(type: type == 'dub' ? 'dub' : 'sub')];
      };
    return (service: service, watchCalls: calls);
  }

  Directory dirOf(String key) => Directory('${downloads.path}$sep$key');

  void writeManifest(String key, DownloadManifest manifest) {
    final dir = dirOf(key)..createSync(recursive: true);
    File('${dir.path}${sep}manifest.json')
        .writeAsStringSync(jsonEncode(manifest.toJson()));
  }

  DownloadManifest subManifest({String resolution = '720p'}) =>
      DownloadManifest.anikoto(
        server: _server(),
        episodeId: _episodeId,
        resolution: resolution,
      );

  group('DownloadManifest', () {
    test('a Sub/Dub manifest round-trips its source, episode and type', () {
      final m = DownloadManifest.fromJson(subManifest().toJson());
      expect(m.source, anikotoManifestSource);
      expect(m.episodeId, _episodeId);
      expect(m.streamType, 'softsub');
      expect(m.embedUrl, _embed);
      expect(m.referer, 'https://megaplay.buzz/');
      expect(m.resolution, '720p');
      expect(m.audioName, 'Sub');
      expect(m.audioLang, '');
    });

    test('a dub server asks for the dub group', () {
      final m = DownloadManifest.anikoto(
          server: _server(type: 'dub'), episodeId: _episodeId, resolution: '');
      expect(m.streamType, 'dub');
      expect(m.audioName, 'Dub');
    });

    test('a Hindi manifest is written exactly as before', () {
      const m = DownloadManifest(
          embedUrl: 'https://as-cdn26.top/video/x',
          referer: 'r',
          resolution: '720p',
          audioLang: 'hin',
          audioName: 'Hindi');
      expect(m.toJson().keys,
          ['embedUrl', 'referer', 'resolution', 'audioLang', 'audioName']);
      expect(DownloadManifest.fromJson(m.toJson()).source, '');
    });
  });

  group('probeAnikoto (before the ad)', () {
    test('reads the master and proves the first segment is video', () async {
      final cdn = _Cdn(segments: 5);
      final b = build(cdn);

      final probe = await b.service.probeAnikoto(_server());

      expect(probe.master.variants.map((v) => v.name),
          ['1080p', '720p', '480p']);
      expect(probe.durationSeconds, closeTo(5 * 4.004, 0.001));
      // The server on screen is used as it is: no second /watch.
      expect(b.watchCalls, isEmpty);
      final segment = cdn.segmentRequests.single;
      expect(segment.headers['Range'], startsWith('bytes=0-'));
      for (final r in cdn.requests) {
        expect(r.headers['Referer'], 'https://megaplay.buzz/');
        expect(r.headers['User-Agent'], fireplayerDesktopUa);
      }
    });

    test('a segment that is a web page means "not on this server"', () async {
      final cdn = _Cdn()
        ..bodies['/anime/aa/bb/seg-f3-00000.ico'] =
            utf8.encode('<html>${'blocked ' * 400}</html>');
      final b = build(cdn);
      await expectLater(b.service.probeAnikoto(_server()),
          throwsA(isA<UnsupportedPlaylist>()));
    });

    test('a playlist pointing at this phone is refused before any request',
        () async {
      final cdn = _Cdn()
        ..master = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,NAME="720p"\n'
            'https://127.0.0.1:8080/index.m3u8\n';
      final b = build(cdn);
      await expectLater(b.service.probeAnikoto(_server()),
          throwsA(isA<UnsupportedPlaylist>()));
      expect(cdn.requests.where((r) => r.uri.host == '127.0.0.1'), isEmpty);
    });

    test('a server with no direct stream is "not on this server"', () async {
      final b = build(_Cdn());
      final bare = Server(id: 'x', serverId: _embed, label: 'x', type: 'sub');
      await expectLater(
          b.service.probeAnikoto(bare), throwsA(isA<UnsupportedPlaylist>()));
    });
  });

  group('a Sub/Dub download run', () {
    test('asks /watch afresh, saves every segment and the English subtitles',
        () async {
      final cdn = _Cdn(segments: 4);
      final b = build(cdn);
      const key = 'bc2-ep1';
      writeManifest(key, subManifest());
      b.service.items.add(_item(key));

      await b.service.downloadForTest(key);

      expect(b.watchCalls, ['$_episodeId|softsub']);
      final dir = dirOf(key);
      for (var i = 0; i < 4; i++) {
        final f = File('${dir.path}$sep${segmentName('v', i)}');
        expect(f.readAsBytesSync(), _ts(), reason: 'segment $i');
      }
      expect(File('${dir.path}${sep}subtitles.vtt').readAsStringSync(), _vtt);
      expect(File('${dir.path}${sep}master.m3u8').readAsStringSync(),
          contains('NAME="720p"'));
      expect(File('${dir.path}${sep}video.m3u8').existsSync(), isTrue);
      expect(cdn.requests.where((r) => r.uri.path.endsWith('index-f2.m3u8')),
          hasLength(1));
      // Only English was fetched.
      expect(
          cdn.requests
              .where((r) => r.uri.host == 'api.mugenstream.fun')
              .map((r) => r.uri.toString()),
          [_subUrl]);
      final item = b.service.items.single;
      expect(item.status, DownloadStatus.done);
      expect(item.totalBytes, 4 * _ts().length);
      expect(item.resolution, '720p');
      expect(b.service.subtitlePathFor(key), completion(isNotNull));
    });

    test('one CDN host: never more than 6 segments in flight', () async {
      final cdn = _Cdn(segments: 30)
        ..segmentDelay = const Duration(milliseconds: 5);
      final b = build(cdn);
      writeManifest('many', subManifest());

      await b.service.downloadForTest('many');

      expect(cdn.segmentRequests, hasLength(30));
      expect(cdn.maxInFlight, lessThanOrEqualTo(6));
      expect(cdn.maxInFlight, greaterThan(1));
    });

    test('an image header in front of the TS is dropped', () async {
      final cdn = _Cdn(segments: 1)
        ..bodies['/anime/aa/bb/seg-f2-00000.ico'] = [
          ...List.filled(252, 0x89),
          ..._ts()
        ];
      final b = build(cdn);
      writeManifest('png', subManifest());

      await b.service.downloadForTest('png');

      expect(File('${dirOf('png').path}$sep${segmentName('v', 0)}')
          .readAsBytesSync(), _ts());
    });

    test('a segment that is not video fails the run, and is not kept',
        () async {
      final cdn = _Cdn(segments: 2)
        ..bodies['/anime/aa/bb/seg-f2-00001.jpg'] =
            utf8.encode('<html>${'blocked ' * 400}</html>');
      final b = build(cdn);
      writeManifest('bad', subManifest());

      Object? error;
      try {
        await b.service.downloadForTest('bad');
      } catch (e) {
        error = e;
      }
      expect(error, isA<NotVideoSegment>());
      expect(classifyFailure(error!), 'The server refused this download');
      expect(File('${dirOf('bad').path}$sep${segmentName('v', 1)}')
          .existsSync(), isFalse);
    });

    test('a subtitle host that fails costs the video nothing', () async {
      final cdn = _Cdn(segments: 2)..subtitleStatus = 500;
      final b = build(cdn);
      writeManifest('nosub', subManifest());
      b.service.items.add(_item('nosub'));

      await b.service.downloadForTest('nosub');

      expect(b.service.items.single.status, DownloadStatus.done);
      expect(File('${dirOf('nosub').path}${sep}subtitles.vtt').existsSync(),
          isFalse);
      // Asked once beside the segments and once more at the end.
      expect(cdn.requests.where((r) => r.uri.host == 'api.mugenstream.fun'),
          hasLength(2));
    });

    test('a subtitle host that hangs is given up on, the video is not',
        () async {
      final cdn = _Cdn(segments: 2)..subtitleHang = Completer<void>();
      final b = build(cdn);
      b.service.subtitleTimeout = const Duration(milliseconds: 100);
      writeManifest('hang', subManifest());
      b.service.items.add(_item('hang'));

      await b.service
          .downloadForTest('hang')
          .timeout(const Duration(seconds: 5));

      expect(b.service.items.single.status, DownloadStatus.done);
      cdn.subtitleHang!.complete();
    });

    test('a subtitle answer that is not WebVTT is not kept', () async {
      final cdn = _Cdn(segments: 1)
        ..bodies['/proxy/fetch'] = utf8.encode('<html>error</html>');
      final b = build(cdn);
      writeManifest('html', subManifest());

      await b.service.downloadForTest('html');

      expect(File('${dirOf('html').path}${sep}subtitles.vtt').existsSync(),
          isFalse);
    });

    test('a dub asks for the dub group and keeps no subtitles', () async {
      final cdn = _Cdn(segments: 1);
      final b = build(cdn);
      writeManifest(
          'dub',
          DownloadManifest.anikoto(
              server: _server(type: 'dub'),
              episodeId: _episodeId,
              resolution: '720p'));
      // Left by an earlier Sub run of the same episode.
      File('${dirOf('dub').path}${sep}subtitles.vtt').writeAsStringSync(_vtt);

      await b.service.downloadForTest('dub');

      expect(b.watchCalls, ['$_episodeId|dub']);
      expect(cdn.requests.where((r) => r.uri.host == 'api.mugenstream.fun'),
          isEmpty);
      expect(File('${dirOf('dub').path}${sep}subtitles.vtt').existsSync(),
          isFalse);
    });

    test('a 403 mid-run asks /watch once more and carries on', () async {
      final cdn = _Cdn(segments: 3)
        ..forbidOnce.add('/anime/aa/bb/seg-f2-00002.html');
      final b = build(cdn);
      writeManifest('403', subManifest());

      await b.service.downloadForTest('403');

      expect(b.watchCalls, hasLength(2));
      expect(File('${dirOf('403').path}$sep${segmentName('v', 2)}')
          .existsSync(), isTrue);
      // The two segments already on disk were not fetched again.
      expect(cdn.segmentRequests, hasLength(4));
    });

    test('the episode gone from /watch is "can\'t be downloaded"', () async {
      final b = build(_Cdn(), servers: const []);
      writeManifest('gone', subManifest());
      await expectLater(b.service.downloadForTest('gone'),
          throwsA(isA<UnsupportedPlaylist>()));
    });

    test('a rung no longer listed: the nearest below, written on the row',
        () async {
      final cdn = _Cdn(segments: 1)
        ..master = '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=5500000,RESOLUTION=1920x1080,NAME="1080p"\n'
            'index-f1.m3u8\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,NAME="480p"\n'
            'index-f3.m3u8\n';
      final b = build(cdn);
      writeManifest('rung', subManifest());
      b.service.items.add(_item('rung'));

      await b.service.downloadForTest('rung');

      expect(b.service.items.single.resolution, '480p');
      expect(cdn.requests.where((r) => r.uri.path.endsWith('index-f3.m3u8')),
          hasLength(1));
    });
  });
}
