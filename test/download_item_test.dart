import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/download_item.dart';

void main() {
  group('downloadKeyFromEpisodeLink', () {
    test('slugs the episode path', () {
      expect(downloadKeyFromEpisodeLink('/episode/one-piece-1x5/'),
          'one-piece-1x5');
    });

    test('handles missing trailing slash and uppercase', () {
      expect(downloadKeyFromEpisodeLink('/episode/One-Piece-1x5'),
          'one-piece-1x5');
    });

    test('strips characters outside a-z 0-9 dash', () {
      expect(downloadKeyFromEpisodeLink('/episode/k%20on!!-2x11/'),
          'k-on-2x11');
    });

    test('extracts the path from an absolute episode URL', () {
      expect(
          downloadKeyFromEpisodeLink(
              'https://animesky.app/episode/naruto-1x53/'),
          'naruto-1x53');
    });

    test('falls back to a stable hex key when the path has no slug', () {
      final a = downloadKeyFromEpisodeLink('');
      final b = downloadKeyFromEpisodeLink('');
      expect(a, b);
      expect(a, isNotEmpty);
      expect(RegExp(r'^[a-z0-9-]+$').hasMatch(a), isTrue);
    });
  });

  group('seasonEpisodeFromPath', () {
    test('parses season and episode from the canonical path', () {
      final se = seasonEpisodeFromPath('/episode/one-piece-1x5/');
      expect(se?.season, 1);
      expect(se?.episode, 5);
    });

    test('parses from an absolute episode URL', () {
      final se =
          seasonEpisodeFromPath('https://animesky.app/episode/naruto-1x53/');
      expect(se?.season, 1);
      expect(se?.episode, 53);
    });

    test('returns null for a path without the SxE suffix', () {
      expect(seasonEpisodeFromPath('/episode/some-movie/'), isNull);
    });
  });

  group('DownloadItem json', () {
    final item = DownloadItem(
      key: 'one-piece-1x5',
      animeTitle: 'One Piece',
      animeDetailUrl: '/series/one-piece/',
      posterUrl: 'https://img.example/p.jpg',
      episodeTitle: 'Ep title',
      episodeLink: '/episode/one-piece-1x5/',
      season: 1,
      episodeNumber: 5,
      resolution: '480p',
      audioName: 'Hindi',
      audioLang: 'hin',
      totalBytes: 123456,
      videoSegmentCount: 681,
      audioSegmentCount: 681,
      status: DownloadStatus.downloading,
      createdAt: DateTime.utc(2026, 8, 28, 10, 30),
      failReason: null,
    );

    test('round-trips through json', () {
      final back = DownloadItem.fromJson(item.toJson());
      expect(back.key, item.key);
      expect(back.animeTitle, item.animeTitle);
      expect(back.episodeLink, item.episodeLink);
      expect(back.season, 1);
      expect(back.episodeNumber, 5);
      expect(back.resolution, '480p');
      expect(back.audioLang, 'hin');
      expect(back.totalBytes, 123456);
      expect(back.videoSegmentCount, 681);
      expect(back.audioSegmentCount, 681);
      expect(back.status, DownloadStatus.downloading);
      expect(back.createdAt, item.createdAt);
    });

    test('tolerates an unknown status string', () {
      final json = item.toJson()..['status'] = 'time-travelling';
      expect(DownloadItem.fromJson(json).status, DownloadStatus.paused);
    });

    test('tolerates missing optional fields', () {
      final json = item.toJson()
        ..remove('season')
        ..remove('episodeNumber')
        ..remove('failReason');
      final back = DownloadItem.fromJson(json);
      expect(back.season, isNull);
      expect(back.episodeNumber, isNull);
    });

    test('copyWith can write back the rung that was really downloaded', () {
      expect(item.copyWith(resolution: '360p').resolution, '360p');
      expect(item.copyWith(status: DownloadStatus.done).resolution,
          item.resolution);
    });

    test('isAdult is false unless said, and round-trips when it is', () {
      expect(item.isAdult, isFalse);
      expect(item.toJson()['isAdult'], isFalse);
      expect(DownloadItem.fromJson(item.toJson()).isAdult, isFalse);

      final adult = item.copyWith(isAdult: true);
      expect(adult.isAdult, isTrue);
      expect(adult.toJson()['isAdult'], isTrue);
      final back = DownloadItem.fromJson(adult.toJson());
      expect(back.isAdult, isTrue);
      expect(back.key, item.key);
      expect(back.animeDetailUrl, item.animeDetailUrl);
    });

    test('a download saved before the flag existed reads as not 18+', () {
      final json = item.toJson()..remove('isAdult');
      expect(DownloadItem.fromJson(json).isAdult, isFalse);
    });

    test(
        'a download saved before the flag existed does not say either way, '
        'and stays that way until it is told', () {
      expect(item.adultKnown, isTrue, reason: 'a new download always says');
      expect(DownloadItem.fromJson(item.toJson()).adultKnown, isTrue);

      final old = DownloadItem.fromJson(item.toJson()..remove('isAdult'));
      expect(old.adultKnown, isFalse);
      expect(old.toJson().containsKey('isAdult'), isFalse,
          reason: 'written back as it was: still unanswered next launch');
      final moved = old.copyWith(status: DownloadStatus.paused);
      expect(moved.adultKnown, isFalse);
      expect(moved.toJson().containsKey('isAdult'), isFalse);

      final answered = old.copyWith(isAdult: false);
      expect(answered.adultKnown, isTrue);
      expect(answered.toJson()['isAdult'], isFalse);
      expect(old.copyWith(isAdult: true).toJson()['isAdult'], isTrue);
      expect(DownloadItem.fromJson(answered.toJson()).adultKnown, isTrue);
    });

    test('isAdult is read tolerantly from what a file may hold', () {
      bool parse(Object? raw) =>
          DownloadItem.fromJson(item.toJson()..['isAdult'] = raw).isAdult;
      expect(parse(true), isTrue);
      expect(parse(1), isTrue);
      expect(parse('true'), isTrue);
      expect(parse('1'), isTrue);
      expect(parse(false), isFalse);
      expect(parse(0), isFalse);
      expect(parse(null), isFalse);
      expect(parse('yes please'), isFalse);
      expect(parse(const {'a': 1}), isFalse);
      expect(parse(const [true]), isFalse);
    });

    test('copyWith keeps isAdult through a status change', () {
      final adult = item.copyWith(isAdult: true);
      expect(adult.copyWith(status: DownloadStatus.done).isAdult, isTrue);
      expect(adult.copyWith(resolution: '360p').isAdult, isTrue);
      expect(adult.copyWith(isAdult: false).isAdult, isFalse);
    });
  });

  test('a Sub/Dub episode id makes a stable, distinct key', () {
    expect(downloadKeyFromEpisodeLink(r'black-clover-season-2$ep=1$id=8839'),
        'black-clover-season-2-ep-1-id-8839');
    expect(downloadKeyFromEpisodeLink(r'black-clover-season-2$ep=11$id=8839'),
        isNot(downloadKeyFromEpisodeLink(r'black-clover-season-2$ep=1$id=8839')));
  });
}
