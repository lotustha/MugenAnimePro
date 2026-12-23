@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/model/download_item.dart';

/// Talks to the real anikoto API and its CDN, through the real download
/// engine and its IPv4-pinned client, and saves the first few segments of a
/// real Sub and a real Dub episode. Skipped unless LIVE=1:
///
///   LIVE=1 flutter test test/anikoto_download_live_test.dart
void main() {
  final live = Platform.environment['LIVE'] == '1';
  const episodeId = r'black-clover-season-2$ep=1$id=8839';
  const segments = 4;

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final sep = Platform.pathSeparator;
  final docs = Directory('${Directory.systemTemp.path}${sep}dl_anikoto_live');
  final downloads = Directory('${docs.path}${sep}downloads');

  setUpAll(() async {
    if (!live) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    // The test binding answers every HTTP request with a 400; this test is
    // about the real network.
    HttpOverrides.global = null;
    docs.createSync(recursive: true);
    if (downloads.existsSync()) downloads.deleteSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => docs.path);
    await GetStorage.init();
  });

  Future<void> run(String type) async {
    final api = AnikotoSource(baseUrl: AnikotoSource.defaultBaseUrl);
    final servers = await api.watchServers(episodeId, type);
    // ignore: avoid_print
    print('[$type] ${servers.length} servers: '
        '${servers.map((s) => s.serverId).join(', ')}');
    final server = servers.firstWhere(anikotoServerDownloadable);

    final service = DownloadService()
      ..anikotoWatch = api.watchServers
      ..segmentLimitForTest = segments;

    // The question before the ad.
    final probe = await service.probeAnikoto(server);
    // ignore: avoid_print
    print('[$type] probe: ${probe.master.variants.map(variantLabel).toList()} '
        '${probe.durationSeconds.toStringAsFixed(0)} s, '
        'note: ${anikotoDownloadNote(server)}');
    expect(probe.master.variants, isNotEmpty);
    expect(probe.durationSeconds, greaterThan(60));

    // The run, as the queue would start it, on the smallest rung.
    final key = downloadKeyFromEpisodeLink('$episodeId-$type');
    final dir = Directory('${downloads.path}$sep$key')
      ..createSync(recursive: true);
    final manifest = DownloadManifest.anikoto(
        server: server, episodeId: episodeId, resolution: '480p');
    File('${dir.path}${sep}manifest.json')
        .writeAsStringSync(jsonEncode(manifest.toJson()));
    service.items.add(DownloadItem(
      key: key,
      animeTitle: 'Black Clover Season 2',
      animeDetailUrl: 'black-clover-season-2',
      posterUrl: '',
      episodeTitle: 'Episode 1',
      episodeLink: episodeId,
      season: null,
      episodeNumber: 1,
      resolution: '480p',
      audioName: manifest.audioName,
      audioLang: '',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: DownloadStatus.queued,
      createdAt: DateTime.now(),
    ));

    final clock = Stopwatch()..start();
    await service.downloadForTest(key);
    final item = service.items.single;
    // ignore: avoid_print
    print('[$type] run: ${clock.elapsedMilliseconds} ms, rung ${item.resolution}, '
        '${item.videoSegmentCount} segments listed');
    expect(item.resolution, '480p');
    expect(item.videoSegmentCount, greaterThan(segments));

    for (var i = 0; i < segments; i++) {
      final f = File('${dir.path}$sep${segmentName('v', i)}');
      final bytes = f.readAsBytesSync();
      // ignore: avoid_print
      print('[$type] ${segmentName('v', i)}: ${bytes.length} bytes');
      expect(tsSyncOffset(bytes), 0, reason: 'segment $i is TS from byte 0');
      expect(bytes.length % 188, 0);
    }
    expect(File('${dir.path}$sep${segmentName('v', segments)}').existsSync(),
        isFalse);

    final subs = File('${dir.path}$sep$offlineSubtitleFile');
    if (type == 'dub') {
      expect(subs.existsSync(), isFalse);
    } else {
      final text = subs.readAsStringSync();
      // ignore: avoid_print
      print('[$type] subtitles: ${text.length} chars, '
          '${'-->'.allMatches(text).length} cues');
      expect(isWebVtt(text), isTrue);
    }
  }

  test('a real Sub episode: probe, then the first segments and subtitles',
      () => run('softsub'),
      skip: live ? false : 'live network; run with LIVE=1',
      timeout: const Timeout(Duration(minutes: 3)));

  test('a real Dub episode: probe, then the first segments, no subtitles',
      () => run('dub'),
      skip: live ? false : 'live network; run with LIVE=1',
      timeout: const Timeout(Duration(minutes: 3)));
}
