import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';

const _fire = 'https://as-cdn21.top/video/0123456789abcdef0123456789abcdef';
const _plain = 'https://abyss.example/e/xyz';

Server _server(String embed,
        {List<StreamSource> sources = const [],
        Map<String, String> headers = const {},
        List<SubtitleTrack> subs = const []}) =>
    Server(
        id: 'S',
        serverId: embed,
        label: 'S',
        type: 'sub',
        sources: sources,
        headers: headers,
        subtitles: subs);

Future<String?> _noLink(String _) async => fail('fireplayer must not be called');

DioException _dio(DioExceptionType type, {Object? error, int? status}) {
  final request = RequestOptions(path: _fire);
  return DioException(
    requestOptions: request,
    type: type,
    error: error,
    response: status == null
        ? null
        : Response<dynamic>(requestOptions: request, statusCode: status),
  );
}

/// The web plan a fireplayer lookup that throws [error] comes to.
Future<WebPlan> _afterError(Object error) async =>
    await resolvePlayback(_server(_fire), PlayerPreference.native,
        fireplayerLink: (_) async => throw error) as WebPlan;

void main() {
  const hls = StreamSource(file: 'https://cdn/x.m3u8', type: 'hls');

  test('web preference wins even with sources', () async {
    final plan = await resolvePlayback(_server(_plain, sources: [hls]),
        PlayerPreference.web,
        fireplayerLink: _noLink);
    expect(plan, isA<WebPlan>());
    expect((plan as WebPlan).embedUrl, _plain);
  });

  test('hls source plays natively with exactly the server headers', () async {
    const subs = [SubtitleTrack(url: 'https://cdn/en.vtt', lang: 'English')];
    final plan = await resolvePlayback(
        _server(_plain,
            sources: [hls],
            headers: {'Referer': 'https://r/'},
            subs: subs),
        PlayerPreference.native,
        fireplayerLink: _noLink);
    final n = plan as NativePlan;
    expect(n.url, 'https://cdn/x.m3u8');
    expect(n.headers, {'Referer': 'https://r/'});
    expect(n.subtitles, subs);
  });

  group("the page's own subtitles", () {
    const track = SubtitleTrack(url: 'https://s/en', lang: 'English');
    Future<NativePlan> plan(
            Future<List<SubtitleTrack>> Function(String) page,
            {List<SubtitleTrack> own = const []}) async =>
        await resolvePlayback(_server(_fire, subs: own), PlayerPreference.native,
            fireplayerLink: (_) async => 'https://cdn/x.m3u8',
            fireplayerSubtitles: page,
            pageGrace: const Duration(milliseconds: 20)) as NativePlan;

    test('come with the stream, but not to a TV', () async {
      final p = await plan((_) async => [track]);
      expect(p.subtitles, [track]);
      expect(p.fireplayerSubtitles, isTrue);
      expect(p.forCast.subtitles, isEmpty);
      expect(p.forCast.viaProxy, isTrue);
    });

    test('a failing or slow page does not hold the video back', () async {
      expect((await plan((_) async => throw 'x')).subtitles, isEmpty);
      expect((await plan((_) => Completer<List<SubtitleTrack>>().future))
          .subtitles, isEmpty);
    });

    test("are not asked for when the server has its own", () async {
      final p = await plan((_) async => fail('not needed'), own: const [track]);
      expect(p.subtitles, [track]);
      expect(p.fireplayerSubtitles, isFalse);
      expect(p.forCast.subtitles, [track]);
    });
  });

  test('non-hls sources are ignored', () async {
    final plan = await resolvePlayback(
        _server(_plain,
            sources: [const StreamSource(file: 'a.mp4', type: 'mp4')]),
        PlayerPreference.native,
        fireplayerLink: _noLink);
    expect(plan, isA<WebPlan>());
  });

  // Phone logcat, 2026-12-03: ExoPlayer got "Response code: 403" on the
  // playlist when it sent the ajax headers (Origin, X-Requested-With, the
  // full embed URL as Referer). The downloads fetch the same playlists and
  // segments with a desktop UA and the embed host as Referer, and get them.
  test('fireplayer embed with link plays natively with the download headers',
      () async {
    final plan = await resolvePlayback(
        _server(_fire), PlayerPreference.native,
        fireplayerLink: (u) async {
      expect(u, _fire);
      return 'https://cdn/s.m3u8';
    });
    final n = plan as NativePlan;
    expect(n.url, 'https://cdn/s.m3u8');
    expect(n.headers, {
      'User-Agent': fireplayerDesktopUa,
      'Referer': 'https://as-cdn21.top/',
    });
  });

  test('a fireplayer stream never carries the ajax headers', () async {
    final plan = await resolvePlayback(
        _server(_fire, headers: {'Referer': 'https://animesky.top/'}),
        PlayerPreference.native,
        fireplayerLink: (_) async => 'https://cdn/s.m3u8');
    final headers = (plan as NativePlan).headers;
    expect(headers.containsKey('Origin'), isFalse);
    expect(headers.containsKey('X-Requested-With'), isFalse);
    expect(headers['Referer'], isNot(_fire));
  });

  // Phone, 2026-12-03: the link is signed for the requester's IP family, and
  // ExoPlayer's requests left over another one than the lookup's (403 on the
  // playlist). A fireplayer stream is played through the local proxy, so the
  // app makes every request; streams that carry their own source play direct.
  test('only a fireplayer stream is marked for the proxy', () async {
    final fire = await resolvePlayback(
        _server(_fire), PlayerPreference.native,
        fireplayerLink: (_) async => 'https://cdn/s.m3u8');
    expect((fire as NativePlan).viaProxy, isTrue);
    // The headers stay on the plan: they are what the proxy sends upstream.
    expect(fire.headers, fireplayerMediaHeaders(_fire));

    final direct = await resolvePlayback(
        _server(_plain, sources: [hls], headers: {'Referer': 'https://r/'}),
        PlayerPreference.native,
        fireplayerLink: _noLink);
    expect((direct as NativePlan).viaProxy, isFalse);

    // Even on a fireplayer embed, a source of its own plays direct.
    final own = await resolvePlayback(
        _server(_fire, sources: [hls]), PlayerPreference.native,
        fireplayerLink: _noLink);
    expect((own as NativePlan).viaProxy, isFalse);
    expect(const NativePlan('u', {}, []).viaProxy, isFalse);
  });

  test('fireplayer without link falls back to web', () async {
    final plan = await resolvePlayback(
        _server(_fire), PlayerPreference.native,
        fireplayerLink: (_) async => null);
    expect(plan, isA<WebPlan>());
  });

  test('fireplayer throwing falls back to web', () async {
    final plan = await resolvePlayback(
        _server(_fire), PlayerPreference.native,
        fireplayerLink: (_) async => throw Exception('boom'));
    expect((plan as WebPlan).embedUrl, _fire);
  });

  test('plain embed is web', () async {
    final plan = await resolvePlayback(
        _server(_plain), PlayerPreference.native,
        fireplayerLink: _noLink);
    expect(plan, isA<WebPlan>());
  });

  test('a fireplayer lookup that never answers falls back to web after 8 s',
      () {
    fakeAsync((async) {
      PlaybackPlan? plan;
      resolvePlayback(_server(_fire), PlayerPreference.native,
              fireplayerLink: (_) => Completer<String?>().future)
          .then((p) => plan = p);
      async.elapse(const Duration(milliseconds: 7900));
      expect(plan, isNull);
      async.elapse(const Duration(milliseconds: 200));
      expect(plan, isA<WebPlan>());
    });
  });

  // Phone, 2026-12-03: the network was down while the episode opened. The one
  // lookup failed, and the episode stayed on the web player for good although
  // its server has a direct stream. "Could not reach the host" is not "this
  // server has no stream": only the first may be tried again.
  group('nativeRetryable', () {
    test('the host could not be reached: retryable', () async {
      for (final type in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.connectionError,
      ]) {
        final plan = await _afterError(_dio(type));
        expect(plan.nativeRetryable, isTrue, reason: '$type');
        expect(plan.embedUrl, _fire);
      }
    });

    test('an unknown Dio error wrapping a socket or TLS failure: retryable',
        () async {
      for (final Object error in [
        const SocketException('Failed host lookup'),
        const HandshakeException('Connection terminated during handshake'),
      ]) {
        final plan =
            await _afterError(_dio(DioExceptionType.unknown, error: error));
        expect(plan.nativeRetryable, isTrue, reason: '$error');
      }
    });

    test('no answer within the overall budget: retryable', () {
      fakeAsync((async) {
        PlaybackPlan? plan;
        resolvePlayback(_server(_fire), PlayerPreference.native,
                fireplayerLink: (_) => Completer<String?>().future)
            .then((p) => plan = p);
        async.elapse(const Duration(seconds: 9));
        expect((plan as WebPlan).nativeRetryable, isTrue);
      });
    });

    test('the host answered without a link: not retryable', () async {
      for (final link in [null, '']) {
        final plan = await resolvePlayback(
            _server(_fire), PlayerPreference.native,
            fireplayerLink: (_) async => link);
        expect((plan as WebPlan).nativeRetryable, isFalse, reason: '"$link"');
      }
    });

    test('the host answered with an error status: not retryable', () async {
      for (final status in [403, 404, 500, 503]) {
        final plan = await _afterError(
            _dio(DioExceptionType.badResponse, status: status));
        expect(plan.nativeRetryable, isFalse, reason: '$status');
      }
    });

    test('a block page, or any other error: not retryable', () async {
      for (final Object error in [
        const FormatException('getVideo response was not a JSON object'),
        _dio(DioExceptionType.unknown, error: const FormatException('x')),
        _dio(DioExceptionType.unknown),
        _dio(DioExceptionType.cancel),
        _dio(DioExceptionType.badCertificate),
        Exception('boom'),
        ArgumentError('not a fireplayer embed'),
        // Only the resolver's own budget counts as "no answer".
        TimeoutException('thrown by the lookup itself'),
      ]) {
        final plan = await _afterError(error);
        expect(plan.nativeRetryable, isFalse, reason: '$error');
      }
    });

    test('web preference on a fireplayer embed: not retryable', () async {
      final plan = await resolvePlayback(_server(_fire), PlayerPreference.web,
          fireplayerLink: _noLink);
      expect((plan as WebPlan).nativeRetryable, isFalse);
    });

    test('an embed with no direct stream: not retryable', () async {
      final plan = await resolvePlayback(
          _server(_plain), PlayerPreference.native,
          fireplayerLink: _noLink);
      expect((plan as WebPlan).nativeRetryable, isFalse);
    });
  });

  group('lookUpFireplayer', () {
    test('a link is neither declined nor unreachable', () async {
      final found = await lookUpFireplayer(_fire,
          fireplayerLink: (_) async => 'https://cdn/s.m3u8');
      expect(found.link, 'https://cdn/s.m3u8');
      expect(found.unreachable, isFalse);
    });

    test('an empty link is no link', () async {
      final found =
          await lookUpFireplayer(_fire, fireplayerLink: (_) async => '');
      expect(found.link, isNull);
      expect(found.unreachable, isFalse);
    });

    test('a transport error is unreachable', () async {
      final found = await lookUpFireplayer(_fire,
          fireplayerLink: (_) async =>
              throw _dio(DioExceptionType.connectionError));
      expect(found.link, isNull);
      expect(found.unreachable, isTrue);
    });
  });
}
