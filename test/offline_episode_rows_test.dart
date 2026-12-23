import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/offline_episode_rows.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';

DownloadItem item(String link, DownloadStatus status) => DownloadItem(
      key: downloadKeyFromEpisodeLink(link),
      animeTitle: 'Naruto',
      animeDetailUrl: '/anime/naruto',
      posterUrl: '',
      episodeTitle: '',
      episodeLink: link,
      season: null,
      episodeNumber: null,
      resolution: '',
      audioName: '',
      audioLang: '',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime(2026),
    );

void main() {
  test('pairs episodes with their download by episode-link key', () {
    final rows = offlineEpisodeRows(
      [
        Episode(id: 1, episodeLink: '/episode/naruto-1'),
        Episode(id: 2, episodeLink: '/episode/naruto-2'),
      ],
      [item('/episode/naruto-2', DownloadStatus.done)],
    );
    expect(rows, hasLength(2));
    expect(rows[0].download, isNull);
    expect(rows[1].download?.status, DownloadStatus.done);
  });

  test('keeps episode order and tolerates null links', () {
    final rows = offlineEpisodeRows(
      [Episode(id: 3), Episode(id: 1, episodeLink: '/episode/x-1')],
      [item('/episode/x-1', DownloadStatus.downloading)],
    );
    expect(rows.map((r) => r.episode.id), [3, 1]);
    expect(rows[0].download, isNull);
    expect(rows[1].download?.status, DownloadStatus.downloading);
  });
}
