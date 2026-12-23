import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';

import 'support/storage_probe.dart';

/// The downloads index (`downloads_v1`) is a mirror of the `item.json` files
/// on disk, rebuilt on every launch. Rebuilding it used to write it back
/// every time, a flush of the whole default box during the first seconds of
/// Home, whether or not anything had changed.
DownloadItem _item(String key,
        {DownloadStatus status = DownloadStatus.done, int minute = 0}) =>
    DownloadItem(
      key: key,
      animeTitle: 'A',
      animeDetailUrl: '/series/a/',
      posterUrl: '',
      episodeTitle: 'E $key',
      episodeLink: '/episode/$key/',
      season: 1,
      episodeNumber: 1,
      resolution: '480p',
      audioName: 'Hindi',
      audioLang: 'hin',
      totalBytes: 10,
      videoSegmentCount: 10,
      audioSegmentCount: 10,
      status: status,
      createdAt: DateTime.utc(2026, 8, 28, 10, minute),
    );

void main() {
  const indexKey = 'downloads_v1';
  final sep = Platform.pathSeparator;
  late String docs;
  late GetStorage box;

  void putOnDisk(DownloadItem item) {
    File('$docs${sep}downloads$sep${item.key}${sep}item.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(item.toJson()));
  }

  setUpAll(() async {
    docs = useTempStorageDir('gs_download_index');
    await GetStorage.init();
    box = GetStorage();
  });

  setUp(() async {
    await emptyBox(box);
    final downloads = Directory('$docs${sep}downloads');
    if (downloads.existsSync()) downloads.deleteSync(recursive: true);
    Get.reset();
  });

  int Function() indexWrites() {
    var n = 0;
    final stop = box.listenKey(indexKey, (_) => n++);
    addTearDown(stop);
    return () => n;
  }

  List<String> storedKeys() => [
        for (final e in box.read<List>(indexKey) ?? const [])
          (e as Map)['key'] as String
      ];

  test('a launch that finds what the index already holds writes nothing',
      () async {
    putOnDisk(_item('one', minute: 1));
    putOnDisk(_item('two', minute: 2));
    await DownloadService().rebuildIndexFromDisk();
    expect(storedKeys(), ['two', 'one']);

    // The next launch: a new service over the same box and the same disk.
    final writes = indexWrites();
    final next = DownloadService();
    await next.rebuildIndexFromDisk();
    expect(writes(), 0);
    expect(next.items.map((i) => i.key), ['two', 'one']);
  });

  test('the index as it comes back from the box file is still the same',
      () async {
    putOnDisk(_item('one', minute: 1));
    await DownloadService().rebuildIndexFromDisk();
    // What a cold start reads: the JSON text decoded again.
    box.writeInMemory(indexKey, jsonDecode(jsonEncode(box.read(indexKey))));

    final writes = indexWrites();
    await DownloadService().rebuildIndexFromDisk();
    expect(writes(), 0);
  });

  test('a download that appeared on disk is added to the index', () async {
    putOnDisk(_item('one', minute: 1));
    await DownloadService().rebuildIndexFromDisk();

    putOnDisk(_item('two', minute: 2));
    final writes = indexWrites();
    final s = DownloadService();
    await s.rebuildIndexFromDisk();
    expect(writes(), 1);
    expect(storedKeys(), ['two', 'one']);
    expect(s.items.map((i) => i.key), ['two', 'one']);
  });

  test('a download that is gone from disk leaves the index', () async {
    putOnDisk(_item('one', minute: 1));
    putOnDisk(_item('two', minute: 2));
    await DownloadService().rebuildIndexFromDisk();

    Directory('$docs${sep}downloads${sep}two').deleteSync(recursive: true);
    final s = DownloadService();
    await s.rebuildIndexFromDisk();
    expect(storedKeys(), ['one']);
    expect(s.items.map((i) => i.key), ['one']);
  });

  test('a changed status on disk reaches the index', () async {
    putOnDisk(_item('one', status: DownloadStatus.paused));
    await DownloadService().rebuildIndexFromDisk();

    putOnDisk(_item('one', status: DownloadStatus.done));
    await DownloadService().rebuildIndexFromDisk();
    expect((box.read<List>(indexKey)!.single as Map)['status'], 'done');
  });

  // The app died mid-download: disk says "downloading", the index must say
  // "paused", and that correction is saved once, not on every launch.
  test('an interrupted download is stored as paused, once', () async {
    putOnDisk(_item('one', status: DownloadStatus.downloading));
    await DownloadService().rebuildIndexFromDisk();
    expect((box.read<List>(indexKey)!.single as Map)['status'], 'paused');

    final writes = indexWrites();
    final s = DownloadService();
    await s.rebuildIndexFromDisk();
    expect(writes(), 0);
    expect(s.items.single.status, DownloadStatus.paused);
  });

  test('an index the box cannot vouch for is rewritten from disk', () async {
    putOnDisk(_item('one'));
    await box.write(indexKey, 'not a list');
    await DownloadService().rebuildIndexFromDisk();
    expect(storedKeys(), ['one']);
  });

  test('no downloads and no index: an empty index is stored, once', () async {
    await DownloadService().rebuildIndexFromDisk();
    expect(box.read<List>(indexKey), isEmpty);

    final writes = indexWrites();
    await DownloadService().rebuildIndexFromDisk();
    expect(writes(), 0);
  });
}
