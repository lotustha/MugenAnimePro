import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/episode_answer.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/utils/player_failure.dart';

/// Whether our API answered at all, kept apart from whether it had servers.
///
/// From the playback reports of 2026-12-20: a title whose slug the backend
/// could not fetch answered `{"success": false}` in well under a second, and
/// the app said "Check your connection and try again" under a no-wifi icon.
/// The viewer's connection had just carried that answer. A transport failure,
/// the 25s timeout and a clean "no" from our own server were one state.
void main() {
  final request = RequestOptions(path: '/episodeVideoPlayers');

  group('episodeInfoFromBody', () {
    test('the body the backend sends when it cannot fetch the page', () {
      // index.php: scrapeEpisodePlayers, echoed as plain JSON with status 200.
      final info = episodeInfoFromBody(
          {'success': false, 'message': 'Failed to fetch video page content.'});

      expect(info.status, isFalse);
      expect(info.serverAnswered, isTrue);
      expect(failureForEpisodeInfo(info), PlayerFailure.serverFault);
    });

    test('"data": null is an answer too', () {
      final info = episodeInfoFromBody({'success': true, 'data': null});

      expect(info.status, isFalse);
      expect(info.serverAnswered, isTrue);
    });

    test('a normal payload parses as before, and is marked answered', () {
      final info = episodeInfoFromBody({
        'data': {
          'status': true,
          'episodeNumber': '3',
          'dubServers': [
            {
              'id': 'Server 1',
              'serverId': 'https://embed.example/1',
              'label': 'Server 1 Hindi',
              'type': 'dub',
            },
          ],
        },
      });

      expect(info.status, isTrue);
      expect(info.episodeNumber, '3');
      expect(info.dubServers.single.label, 'Server 1 Hindi');
      expect(info.serverAnswered, isTrue);
    });

    test('the reason flags still win over the plain answer', () {
      final info = episodeInfoFromBody({
        'data': {'status': false, 'videoMissing': true},
      });

      expect(info.serverAnswered, isTrue);
      expect(failureForEpisodeInfo(info), PlayerFailure.videoMissing);
    });

    test('a page that is not ours is not an answer', () {
      // A captive portal or a proxy error page: HTML, so a String.
      for (final body in ['<html>Sign in to Wi-Fi</html>', null, 42, []]) {
        final info = episodeInfoFromBody(body);
        expect(info.status, isFalse, reason: '$body');
        expect(info.serverAnswered, isFalse, reason: '$body');
        expect(failureForEpisodeInfo(info), PlayerFailure.noSource,
            reason: '$body');
      }
    });
  });

  group('episodeInfoFromError', () {
    test('an error status is our server answering', () {
      // nginx 502/504 under load: Dio throws, with the response attached.
      final info = episodeInfoFromError(DioException.badResponse(
        statusCode: 502,
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: 502),
      ));

      expect(info.status, isFalse);
      expect(info.serverAnswered, isTrue);
    });

    test('a request that never got an answer is not', () {
      final errors = <Object>[
        DioException.connectionError(
            requestOptions: request, reason: 'offline'),
        DioException.connectionTimeout(
            timeout: const Duration(seconds: 8), requestOptions: request),
        DioException.receiveTimeout(
            timeout: const Duration(seconds: 8), requestOptions: request),
        StateError('not a network error at all'),
      ];
      for (final error in errors) {
        final info = episodeInfoFromError(error);
        expect(info.status, isFalse, reason: '$error');
        expect(info.serverAnswered, isFalse, reason: '$error');
      }
    });
  });

  // The Sub/Dub catalogue asks /watch twice, once per audio type.
  group('AnikotoSource.servers', () {
    final episode =
        Episode(title: 't', id: 1, order: 1, episodeLink: r'a$ep=1$id=2');

    Dio dioWith(void Function(RequestOptions, RequestInterceptorHandler) on) {
      final dio = Dio(BaseOptions(baseUrl: 'http://x'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: on));
      return dio;
    }

    test('answered with nothing to play: our side, not the connection',
        () async {
      final dio = dioWith((o, h) =>
          h.resolve(Response(requestOptions: o, data: {'results': []})));

      final info =
          await AnikotoSource(baseUrl: 'http://x', dio: dio).servers(episode);

      expect(info.status, isFalse);
      expect(info.serverAnswered, isTrue);
      expect(failureForEpisodeInfo(info), PlayerFailure.serverFault);
    });

    test('an error status from /watch is an answer', () async {
      final dio = dioWith((o, h) => h.reject(DioException.badResponse(
            statusCode: 500,
            requestOptions: o,
            response: Response(requestOptions: o, statusCode: 500),
          )));

      final info =
          await AnikotoSource(baseUrl: 'http://x', dio: dio).servers(episode);

      expect(info.status, isFalse);
      expect(info.serverAnswered, isTrue);
    });

    test('neither request got through: the connection is the suspect',
        () async {
      final dio = dioWith((o, h) => h.reject(
          DioException.connectionError(requestOptions: o, reason: 'offline')));

      final info =
          await AnikotoSource(baseUrl: 'http://x', dio: dio).servers(episode);

      expect(info.status, isFalse);
      expect(info.serverAnswered, isFalse);
      expect(failureForEpisodeInfo(info), PlayerFailure.noSource);
    });

    test('one audio type answering is enough to clear the connection',
        () async {
      final dio = dioWith((o, h) {
        if (o.queryParameters['type'] == 'dub') {
          h.reject(
              DioException.connectionError(requestOptions: o, reason: 'reset'));
          return;
        }
        h.resolve(Response(requestOptions: o, data: {'results': []}));
      });

      final info =
          await AnikotoSource(baseUrl: 'http://x', dio: dio).servers(episode);

      expect(info.status, isFalse);
      expect(info.serverAnswered, isTrue);
    });
  });
}
