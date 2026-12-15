import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/pinned_http_client.dart';

const _embed = 'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74';
const _masterUrl = 'https://as-cdn26.top/cdn/hls/abc/master.m3u8?md5=x';

const _master = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",LANGUAGE="hin",NAME="Hindi",DEFAULT=NO,AUTOSELECT=YES,URI="/hls/HINAUDIO"
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1500000,RESOLUTION=1280x720,NAME="720p",AUDIO="audio"
/hls/VID720
''';

const _media = '''
#EXTM3U
#EXT-X-TARGETDURATION:2
#EXTINF:2.0,
https://as-cdn27.top/p/SEG0.js
#EXT-X-ENDLIST
''';

/// Stands in for the embed host and its segment CDN: getVideo, the master,
/// the variant and audio playlists, then the segments they list.
class _Host implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final String body;
    if (options.uri.path == '/player/index.php') {
      body = jsonEncode({'hls': true, 'securedLink': _masterUrl});
    } else if (options.uri.path.endsWith('master.m3u8')) {
      body = _master;
    } else {
      body = _media;
    }
    // text/html, as the host really answers.
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: ['text/html; charset=UTF-8'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final sep = Platform.pathSeparator;
  // GetStorage and the downloads need a documents directory; keep it out of
  // the repo. One fixed folder, reused by every run: GetStorage holds its
  // file open and has no close, so a folder per run could never be removed.
  final docs = Directory('${Directory.systemTemp.path}${sep}dl_headers_test');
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

  // The stream link is signed for the IP family it was asked over (see
  // pinned_http_client.dart). The lookup, the playlists and every segment of
  // a download leave through this one client, so it has to hold one family.
  test('the default client makes its connections through the pinned one', () {
    final dio = DownloadService().client;
    final adapter = dio.httpClientAdapter;
    expect(adapter, isA<IOHttpClientAdapter>());
    expect((adapter as IOHttpClientAdapter).createHttpClient,
        same(newPinnedHttpClient));
    // What it had before, kept.
    expect(dio.options.connectTimeout, const Duration(seconds: 15));
    expect(dio.options.receiveTimeout, const Duration(seconds: 30));
  });

  test('a client that is handed in is used as it is', () {
    final host = _Host();
    final given = Dio()..httpClientAdapter = host;
    final service = DownloadService(dio: given);
    expect(identical(service.client, given), isTrue);
    expect(identical(service.client.httpClientAdapter, host), isTrue);
  });

  test(
      'playlists are fetched with the media headers, getVideo with the ajax '
      'ones', () async {
    final host = _Host();
    final service = DownloadService(dio: Dio()..httpClientAdapter = host);

    final probe = await service.probe(_embed);

    expect(probe.master.variants.single.name, '720p');
    expect(host.requests.map((r) => r.uri.path),
        ['/player/index.php', '/cdn/hls/abc/master.m3u8', '/hls/VID720']);

    final ajax = host.requests[0].headers;
    expect(ajax['X-Requested-With'], 'XMLHttpRequest');
    expect(ajax['Referer'], _embed);

    for (final playlist in host.requests.skip(1)) {
      expect(playlist.headers['User-Agent'], fireplayerDesktopUa);
      expect(playlist.headers['Referer'], 'https://as-cdn26.top/');
      expect(playlist.headers.containsKey('Origin'), isFalse);
      expect(playlist.headers.containsKey('X-Requested-With'), isFalse);
    }
  });

  test('segments are downloaded with the media headers too', () async {
    final host = _Host();
    final service = DownloadService(dio: Dio()..httpClientAdapter = host);
    final dir = Directory('${downloads.path}${sep}ep1')
      ..createSync(recursive: true);
    File('${dir.path}${sep}manifest.json').writeAsStringSync(jsonEncode(
        const DownloadManifest(
      embedUrl: _embed,
      referer: '',
      resolution: '720p',
      audioLang: 'hin',
      audioName: 'Hindi',
    ).toJson()));

    await service.downloadForTest('ep1');

    // One video and one audio segment, both written whole.
    final segments =
        host.requests.where((r) => r.uri.host == 'as-cdn27.top').toList();
    expect(segments.map((r) => r.uri.path), ['/p/SEG0.js', '/p/SEG0.js']);
    expect(File('${dir.path}${sep}v_00000.ts').existsSync(), isTrue);
    expect(File('${dir.path}${sep}a_00000.ts').existsSync(), isTrue);

    // Everything after getVideo: three playlists and the two segments.
    final media = host.requests.skip(1).toList();
    expect(media, hasLength(5));
    for (final request in media) {
      expect(request.headers['User-Agent'], fireplayerDesktopUa,
          reason: '${request.uri}');
      expect(request.headers['Referer'], 'https://as-cdn26.top/',
          reason: '${request.uri}');
      expect(request.headers.containsKey('Origin'), isFalse);
      expect(request.headers.containsKey('X-Requested-With'), isFalse);
    }
  });
}
