import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_home_model.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/home_screen/views/offline_home_view.dart';

import 'support/storage_probe.dart';

/// The offline Downloads list said "Watched · 149 MB" for an episode the
/// viewer had opened online and left after 35 seconds of 23:49. The row read
/// the watch history, which both players write the moment an episode
/// STARTS -- so every episode ever opened read as finished. "Watched" now
/// means what the app counts as finished: played to within 5 s of the end
/// (the rule `DownloadService.saveWatchPosition` already used to drop a
/// download out of "continue").

/// History as the watch page leaves it: every episode that was opened.
class _History extends GetxService implements LocalStorageService {
  final opened = <Episode>[];

  @override
  List<Episode> getThisAnimeWatchedEpisodeList(SmallAnimeDetail anime) =>
      List.of(opened);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _mb = 1024 * 1024;
const _episodeMs = (23 * 60 + 49) * 1000;

DownloadItem _ep(int n) => DownloadItem(
      key: 'black-clover-2x$n',
      animeTitle: 'Black Clover',
      animeDetailUrl: '/series/black-clover/',
      posterUrl: '',
      episodeTitle: '',
      episodeLink: '/episode/black-clover-2x$n/',
      season: 2,
      episodeNumber: n,
      resolution: '720p',
      audioName: 'Hindi',
      audioLang: '',
      totalBytes: 149 * _mb,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: DownloadStatus.done,
      createdAt: DateTime.utc(2026, 12, 14),
    );

Episode _opened(DownloadItem d) => Episode(
      title: d.episodeTitle,
      episodeLink: d.episodeLink,
      order: d.episodeNumber,
      isWatched: true,
    );

void main() {
  late _History history;
  late DownloadService downloads;

  setUpAll(() async {
    useTempStorageDir('gs_offline_watched');
    await GetStorage.init();
  });

  setUp(() async {
    await emptyBox(GetStorage());
    Get.reset();
    history = Get.put<LocalStorageService>(_History()) as _History;
    downloads = Get.put(DownloadService());
  });

  OfflineEpisode row(DownloadItem d) => buildOfflineHome(
        items: [d],
        manga: const [],
        spotOf: downloads.watchPosition,
        watchedOf: offlineWatchedLookup(),
      ).series.single.episodes.single;

  test('opened online and left after 35 s: not Watched', () {
    final ep2 = _ep(2);
    history.opened.add(_opened(ep2)); // the watch page marks at start
    expect(offlineWatchedLookup()(ep2), isFalse);
    final r = row(ep2);
    expect(r.watched, isFalse);
    expect(r.status, '720p · 149 MB');
  });

  test('a few seconds into the download: time left, not Watched', () {
    final ep2 = _ep(2);
    history.opened.add(_opened(ep2)); // the offline player marks at start too
    downloads.saveWatchPosition(ep2.key, 35000, _episodeMs);
    final r = row(ep2);
    expect(r.watched, isFalse);
    expect(r.status, '24m left · 149 MB');
  });

  test('played to the end offline: Watched', () {
    final ep1 = _ep(1);
    history.opened.add(_opened(ep1));
    downloads.saveWatchPosition(ep1.key, 600000, _episodeMs);
    downloads.saveWatchPosition(ep1.key, _episodeMs - 300, _episodeMs);
    expect(downloads.watchedToEnd(ep1.key), isTrue);
    final r = row(ep1);
    expect(r.watched, isTrue);
    expect(r.status, 'Watched · 149 MB');
  });

  test('within the last 5 s counts as finished; before it does not', () {
    final ep = _ep(3);
    downloads.saveWatchPosition(ep.key, _episodeMs - 5001, _episodeMs);
    expect(downloads.watchedToEnd(ep.key), isFalse);
    downloads.saveWatchPosition(ep.key, _episodeMs - 5000, _episodeMs);
    expect(downloads.watchedToEnd(ep.key), isTrue);
  });

  test('finishing is per episode', () {
    downloads.saveWatchPosition(_ep(1).key, _episodeMs, _episodeMs);
    expect(offlineWatchedLookup()(_ep(1)), isTrue);
    expect(offlineWatchedLookup()(_ep(2)), isFalse);
  });

  test('watching it again keeps the time left on top until it ends', () {
    final ep = _ep(1);
    downloads.saveWatchPosition(ep.key, _episodeMs, _episodeMs);
    downloads.saveWatchPosition(ep.key, 120000, _episodeMs);
    final r = row(ep);
    expect(r.watched, isFalse);
    expect(r.status, '22m left · 149 MB');
  });

  test('deleting the download forgets that it was finished', () async {
    final ep = _ep(1);
    downloads.items.add(ep);
    downloads.saveWatchPosition(ep.key, _episodeMs, _episodeMs);
    await downloads.delete(ep.key);
    expect(downloads.watchedToEnd(ep.key), isFalse);
  });
}
