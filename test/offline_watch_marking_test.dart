import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/offline_watch_marking.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';

DownloadItem item({String episodeLink = '/episode/naruto-1x3'}) =>
    DownloadItem(
      key: downloadKeyFromEpisodeLink(episodeLink),
      animeTitle: 'Naruto',
      animeDetailUrl: '/series/naruto/',
      posterUrl: 'https://x/p.jpg',
      episodeTitle: 'Sasuke and Sakura',
      episodeLink: episodeLink,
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

  test('a download saved before the source moved marks today\'s episode', () {
    // The download keeps the link it was made with. Played offline it is
    // written to the same history the watch page reads, where the episode now
    // arrives under the new site: one episode, one row, and it shows watched.
    final played = episodeOfDownload(
        item(episodeLink: 'https://animesky.app/episode/naruto-1x3/'));
    final listed = Episode(
        order: 3, episodeLink: 'https://animesalt.cx/episode/naruto-1x3/');
    expect(isEpisodeWatched(listed, watchedKeysOf([played])), isTrue);
    expect(sameStoredEpisode(played, listed), isTrue);
    // Another episode of the same title is still its own row.
    expect(
        sameStoredEpisode(
            played,
            Episode(
                order: 4,
                episodeLink: 'https://animesalt.cx/episode/naruto-1x4/')),
        isFalse);
  });
}
