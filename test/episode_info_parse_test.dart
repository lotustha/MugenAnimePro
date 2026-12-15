import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

/// Parsing an episode's server list must never throw.
///
/// From Crashlytics, first day of crash reporting on 14.9.5: 69 events across
/// 14 users of
///   type 'Null' is not a subtype of type 'Map<String, dynamic>'
/// out of ApiServiceProvider.getEpisodeInfo. The backend answers
/// {"data": null} whenever it cannot resolve players for an episode, and the
/// old parser handed that straight to a Map-typed fromJson. The user saw a
/// spinner that never stopped, because the throw also skipped the line that
/// cleared it.
///
/// Same shape as the season-list bug in episode_list_parse_test.dart: a
/// backend that fails on one episode is ordinary, a client that dies on it is
/// not.
void main() {
  group('EpisodeInfo.fromJson', () {
    test('a normal payload parses', () {
      final info = EpisodeInfo.fromJson({
        'status': true,
        'episodeNumber': '12',
        'referer': 'https://play.zephyrix.top',
        'dubServers': [
          {
            'id': 'a',
            'serverId': 'https://embed.example/1',
            'label': 'Server 1',
            'type': 'dub',
          },
        ],
      });

      expect(info.status, isTrue);
      expect(info.episodeNumber, '12');
      expect(info.referer, 'https://play.zephyrix.top');
      expect(info.dubServers, hasLength(1));
      expect(info.dubServers.first.serverId, 'https://embed.example/1');
      expect(info.subServers, isEmpty);
      expect(info.rawServers, isEmpty);
    });

    test('a null body is unavailable, not a crash', () {
      final info = EpisodeInfo.fromJson(null);
      expect(info.status, isFalse);
      expect(info.dubServers, isEmpty);
      expect(info.subServers, isEmpty);
      expect(info.rawServers, isEmpty);
    });

    test('an error body with no data is unavailable', () {
      final info = EpisodeInfo.fromJson(
          {'success': false, 'message': 'Failed to fetch players.'});
      expect(info.status, isFalse);
      expect(info.dubServers, isEmpty);
    });

    test('a missing status is false rather than a null bool', () {
      expect(EpisodeInfo.fromJson({'episodeNumber': '3'}).status, isFalse);
    });

    test('server lists that are not lists are dropped', () {
      final info = EpisodeInfo.fromJson({
        'status': true,
        'subServers': 'nope',
        'dubServers': null,
      });
      expect(info.subServers, isEmpty);
      expect(info.dubServers, isEmpty);
    });

    test('one unusable server does not take the rest of the list down', () {
      final info = EpisodeInfo.fromJson({
        'status': true,
        'dubServers': [
          {'id': 'a'}, // no serverId: nothing to play
          'garbage',
          null,
          {'serverId': 'https://embed.example/2', 'label': 'Server 2'},
        ],
      });

      expect(info.dubServers, hasLength(1));
      expect(info.dubServers.first.serverId, 'https://embed.example/2');
      // Missing fields become empty strings, not nulls.
      expect(info.dubServers.first.id, '');
      expect(info.dubServers.first.type, '');
    });

    test('non-string scalars are coerced rather than cast', () {
      final info = EpisodeInfo.fromJson({
        'status': true,
        'episodeNumber': 12,
        'dubServers': [
          {'id': 7, 'serverId': 'https://embed.example/3', 'label': 1}
        ],
      });
      expect(info.episodeNumber, '12');
      expect(info.dubServers.first.id, '7');
      expect(info.dubServers.first.label, '1');
    });

    // 2026-12-13: the body for an episode the host had no file for. Both
    // flags had been on the wire for weeks without the app reading them.
    test('the reason for an empty answer is read', () {
      final info = EpisodeInfo.fromJson({
        'status': false,
        'videoMissing': true,
        'episodeNumber': null,
        'referer': 'https://animesky.app/',
        'subServers': [],
        'dubServers': [],
        'rawServers': [],
      });

      expect(info.status, isFalse);
      expect(info.videoMissing, isTrue);
      expect(info.hostsDown, isFalse);
      expect(info.episodeNumber, isNull);
      expect(info.referer, 'https://animesky.app/');

      expect(
          EpisodeInfo.fromJson({'status': false, 'hostsDown': true}).hostsDown,
          isTrue);
    });

    test('the reason flags default to false and are strict about true', () {
      // Absent on every answer that has servers, on every older cached
      // response, and always for anikoto, which builds its EpisodeInfo by hand.
      final normal = EpisodeInfo.fromJson({'status': true});
      expect(normal.hostsDown, isFalse);
      expect(normal.videoMissing, isFalse);

      expect(EpisodeInfo(status: true).videoMissing, isFalse);
      expect(EpisodeInfo.unavailable().hostsDown, isFalse);

      // Only a real `true` counts, as with `status`.
      final loose = EpisodeInfo.fromJson(
          {'status': false, 'videoMissing': 'true', 'hostsDown': 1});
      expect(loose.videoMissing, isFalse);
      expect(loose.hostsDown, isFalse);
    });

    test('the reason flags survive toJson', () {
      final again = EpisodeInfo.fromJson(
          EpisodeInfo(status: false, videoMissing: true).toJson());
      expect(again.videoMissing, isTrue);
      expect(again.hostsDown, isFalse);
    });

    test('unavailable() is the shape callers check for', () {
      final info = EpisodeInfo.unavailable();
      expect(info.status, isFalse);
      expect(
        [...info.subServers, ...info.dubServers, ...info.rawServers],
        isEmpty,
      );
    });
  });

  group('Server.fromJson', () {
    test('tolerates a malformed stored selection', () {
      final server = Server.fromJson(null);
      expect(server.id, '');
      expect(server.serverId, '');
      expect(server.label, '');
      expect(server.type, '');
    });

    test('round-trips through toJson', () {
      final server = Server.fromJson({
        'id': 'a',
        'serverId': 'https://embed.example/1',
        'label': 'Server 1',
        'type': 'dub',
      });
      final again = Server.fromJson(server.toJson());
      expect(again.id, 'a');
      expect(again.serverId, 'https://embed.example/1');
      expect(again.label, 'Server 1');
      expect(again.type, 'dub');
    });
  });
}
