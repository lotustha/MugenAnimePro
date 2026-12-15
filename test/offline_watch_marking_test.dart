import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/offline_watch_marking.dart';
import 'package:suraj_anime/app/model/download_item.dart';

DownloadItem item() => DownloadItem(
      key: downloadKeyFromEpisodeLink('/episode/naruto-1x3'),
      animeTitle: 'Naruto',
      animeDetailUrl: '/series/naruto/',
      posterUrl: 'https://x/p.jpg',
      episodeTitle: 'Sasuke and Sakura',
      episodeLink: '/episode/naruto-1x3',
      season: 1,
      episodeNumber: 3,
      resolution: '240p',
      audioName: '',
      audioLang: 'hi',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: DownloadStatus.done,
      createdAt: DateTime(2026),
    );

void main() {
  test('animeDetailOfDownload carries the identity history keys on', () {
    final a = animeDetailOfDownload(item());
    expect(a.title, 'Naruto');
    expect(a.detailUrl, '/series/naruto/');
    expect(a.imageUrl, 'https://x/p.jpg');
  });

  test('episodeOfDownload keys by link and lands watched', () {
    final e = episodeOfDownload(item());
    expect(e.episodeLink, '/episode/naruto-1x3');
    expect(e.order, 3);
    expect(e.title, 'Sasuke and Sakura');
    expect(e.isWatched, isTrue);
  });
}
