import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/download_index.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/download_item.dart';

DownloadItem _item(String key, DownloadStatus status, {int minute = 0}) {
  return DownloadItem(
    key: key,
    animeTitle: 'A',
    animeDetailUrl: '/series/a/',
    posterUrl: '',
    episodeTitle: 'E',
    episodeLink: '/episode/$key/',
    season: 1,
    episodeNumber: 1,
    resolution: '480p',
    audioName: 'Hindi',
    audioLang: 'hin',
    totalBytes: 0,
    videoSegmentCount: 10,
    audioSegmentCount: 10,
    status: status,
    createdAt: DateTime.utc(2026, 8, 28, 10, minute),
  );
}

DownloadItem _ep({
  required String key,
  required String detailUrl,
  required int season,
  required int episode,
  DownloadStatus status = DownloadStatus.done,
}) {
  return DownloadItem(
    key: key,
    animeTitle: detailUrl,
    animeDetailUrl: detailUrl,
    posterUrl: '',
    episodeTitle: 'E$episode',
    episodeLink: '/episode/$key/',
    season: season,
    episodeNumber: episode,
    resolution: '240p',
    audioName: 'Hindi',
    audioLang: 'hin',
    totalBytes: 0,
    videoSegmentCount: 1,
    audioSegmentCount: 1,
    status: status,
    createdAt: DateTime.utc(2026, 8, 28),
  );
}

void main() {
  test('in-flight statuses normalize to paused after a restart', () {
    final out = normalizeDiskIndex([
      _item('a', DownloadStatus.downloading),
      _item('b', DownloadStatus.fetching),
      _item('c', DownloadStatus.queued),
      _item('d', DownloadStatus.done),
      _item('e', DownloadStatus.failed),
      _item('f', DownloadStatus.paused),
    ]);
    final byKey = {for (final i in out) i.key: i.status};
    expect(byKey['a'], DownloadStatus.paused);
    expect(byKey['b'], DownloadStatus.paused);
    expect(byKey['c'], DownloadStatus.paused);
    expect(byKey['d'], DownloadStatus.done);
    expect(byKey['e'], DownloadStatus.failed);
    expect(byKey['f'], DownloadStatus.paused);
  });

  test('sorted newest first', () {
    final out = normalizeDiskIndex([
      _item('old', DownloadStatus.done, minute: 1),
      _item('new', DownloadStatus.done, minute: 30),
    ]);
    expect(out.map((e) => e.key).toList(), ['new', 'old']);
  });

  group('classifyFailure', () {
    final req = RequestOptions(path: 'https://x');

    test('storage full', () {
      expect(
        classifyFailure(const FileSystemException(
            'write failed', '/x', OSError('No space left on device', 28))),
        'Not enough storage',
      );
    });

    test('network trouble', () {
      expect(
        classifyFailure(
            DioException(requestOptions: req, type: DioExceptionType.connectionError)),
        'Network error — check your connection',
      );
      expect(
        classifyFailure(DioException(
            requestOptions: req, type: DioExceptionType.receiveTimeout)),
        'Network error — check your connection',
      );
    });

    test('a 403 that survived the re-sign', () {
      expect(
        classifyFailure(DioException(
          requestOptions: req,
          type: DioExceptionType.badResponse,
          response: Response(requestOptions: req, statusCode: 403),
        )),
        'The server refused this download',
      );
    });

    test('unsupported playlist', () {
      expect(classifyFailure(UnsupportedPlaylist('EXT-X-KEY')),
          "This episode can't be downloaded");
    });

    test('anything else', () {
      expect(classifyFailure(StateError('x')), 'Download failed');
    });
  });

  group('groupDownloads', () {
    final items = [
      _ep(key: 'a-1x2', detailUrl: '/series/a/', season: 1, episode: 2),
      _ep(key: 'a-1x1', detailUrl: '/series/a/', season: 1, episode: 1),
      _ep(
          key: 'b-1x1',
          detailUrl: '/series/b/',
          season: 1,
          episode: 1,
          status: DownloadStatus.downloading),
    ];

    test('groups by anime with episodes in ascending order', () {
      final g = groupDownloads(items);
      final a = g.firstWhere((x) => x.detailUrl == '/series/a/');
      expect(a.items.map((e) => e.key).toList(), ['a-1x1', 'a-1x2']);
      expect(g.length, 2);
    });

    test('search matches anime title', () {
      final g = groupDownloads(items, query: '/series/a');
      // _ep sets animeTitle = detailUrl, so "/series/a" matches anime A only.
      expect(g.length, 1);
      expect(g.first.detailUrl, '/series/a/');
    });

    test('status filter narrows to matching items', () {
      final ready = groupDownloads(items, filter: DownloadFilter.ready);
      expect(ready.every((x) => x.detailUrl == '/series/a/'), isTrue);
      final active = groupDownloads(items, filter: DownloadFilter.active);
      expect(active.single.detailUrl, '/series/b/');
    });

    test('empty when nothing matches', () {
      expect(groupDownloads(items, query: 'zzz'), isEmpty);
    });
  });

  group('nextDownloadedAfter', () {
    final list = [
      _ep(key: 'a-1x1', detailUrl: '/series/a/', season: 1, episode: 1),
      _ep(key: 'a-1x2', detailUrl: '/series/a/', season: 1, episode: 2),
      _ep(key: 'a-2x1', detailUrl: '/series/a/', season: 2, episode: 1),
      _ep(key: 'b-1x1', detailUrl: '/series/b/', season: 1, episode: 1),
      _ep(
          key: 'a-1x3',
          detailUrl: '/series/a/',
          season: 1,
          episode: 3,
          status: DownloadStatus.downloading), // not done → skipped
    ];

    test('returns the next done episode of the same anime', () {
      final cur = list[0]; // a S1E1
      final next = nextDownloadedAfterIn(cur, list);
      expect(next?.key, 'a-1x2');
    });

    test('crosses into the next season when the season ends', () {
      final cur = list[1]; // a S1E2 — S1E3 is not done, so next is S2E1
      final next = nextDownloadedAfterIn(cur, list);
      expect(next?.key, 'a-2x1');
    });

    test('never returns another anime', () {
      final cur = list[2]; // a S2E1 — nothing after in anime A that is done
      expect(nextDownloadedAfterIn(cur, list), isNull);
    });

    test('ignores items that are not done', () {
      // a S1E2 → skips the downloading S1E3, lands on S2E1 (already covered),
      // and a lone downloading item has no successor.
      final onlyPending = [
        _ep(
            key: 'a-1x1',
            detailUrl: '/series/a/',
            season: 1,
            episode: 1),
        _ep(
            key: 'a-1x2',
            detailUrl: '/series/a/',
            season: 1,
            episode: 2,
            status: DownloadStatus.failed),
      ];
      expect(nextDownloadedAfterIn(onlyPending[0], onlyPending), isNull);
    });
  });
}
