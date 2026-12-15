import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_surface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

// Phone, 2026-12-03: a Hindi episode opened while the network was down. The
// one stream lookup failed, the web player took the episode and kept it after
// the network came back, although its server has a direct stream. A web plan
// whose lookup never reached the host is now asked again in the background.

const _fire = 'https://ravok.buzz/video/8757150decbd89b0f5442ca3db4d0e0e?p=1';
const _link = 'https://cdn.example/hls/master.m3u8';
const _retryable = WebPlan(_fire, nativeRetryable: true);
const _subs = [SubtitleTrack(url: 'https://cdn/en.vtt', lang: 'English')];

class _WebSurface implements PlaybackSurface {
  int? playhead;

  @override
  int? get playheadSeconds => playhead;
  @override
  bool get paused => false;
  @override
  bool get canSeek => false;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(int seconds) async {}
}

class _Driver with PlaybackSurfaceDriver, NativePlaybackDriver {
  final web = _WebSurface();
  final notices = <String>[];

  /// Every native player asked for, as (plan, startAt).
  final built = <(NativePlan, int)>[];

  /// What the viewer wants: the episode override or the Settings preference.
  var wantsNative = true;

  /// How often the web view was let go for a native player.
  var leftWeb = 0;

  @override
  PlaybackSurface? activeSurface;

  @override
  PlaybackSurface get webSurface => web;

  @override
  bool get viewerWantsNative => wantsNative;

  @override
  void leaveWebForNative() => leftWeb++;

  @override
  void showPlaybackNotice(String message) => notices.add(message);

  @override
  NativePlaybackController createNativePlayer(NativePlan plan,
      {required int startAt, required void Function() onFailed}) {
    built.add((plan, startAt));
    return NativePlaybackController(
      plan: plan,
      host: NativePlaybackHost(
        updateWatchProgress: (_, {positionSeconds}) {},
        onPlaybackStateChanged: (_) {},
        onEpisodeFinished: () {},
        autoSkip: () => false,
        noteAutoSkipped: (_) {},
        onFailed: onFailed,
      ),
      startAt: startAt,
      fetchText: (uri, headers) async => '#EXTM3U\n',
    );
  }
}

DioException _unreachable() => DioException(
      requestOptions: RequestOptions(path: _fire),
      type: DioExceptionType.connectionError,
    );

DioException _refused(int status) {
  final request = RequestOptions(path: _fire);
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response<dynamic>(requestOptions: request, statusCode: status),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeVideoPlatform platform;

  setUp(() {
    // Release at once: there are no frames under fake_async.
    afterNextFrame = (action) => action();
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
  });

  /// A driver whose lookups are answered by [answer], and the moment (since
  /// the test began) each lookup was made.
  (_Driver, List<Duration>) driver(
      FakeAsync async, Future<String?> Function(int attempt) answer) {
    final asked = <Duration>[];
    final d = _Driver()
      ..fireplayerLookup = (embedUrl) {
        expect(embedUrl, _fire);
        asked.add(async.elapsed);
        return answer(asked.length);
      };
    return (d, asked);
  }

  const s = Duration(seconds: 1);
  const longAfter = Duration(minutes: 10);

  test('the schedule is 3, 6, 12, 20 and 30 s', () {
    expect(kNativeRetryDelays, [s * 3, s * 6, s * 12, s * 20, s * 30]);
    expect(_Driver().nativeRetryDelays, kNativeRetryDelays);
  });

  test('a retryable web plan asks again after 3 s and plays natively', () {
    fakeAsync((async) {
      final (d, asked) = driver(async, (_) async => _link);
      d.web.playhead = 42;
      d.showPlan(_retryable, startAt: 42, serverId: 'srv-1', subtitles: _subs);
      expect(d.activeSurface, same(d.web));

      async.elapse(const Duration(milliseconds: 2900));
      expect(asked, isEmpty);
      async.elapse(const Duration(milliseconds: 200));
      expect(asked, hasLength(1));

      expect(d.nativePlayer.value, isNotNull);
      expect(d.activeSurface, same(d.nativePlayer.value));
      expect(d.leftWeb, 1);
      final (plan, startAt) = d.built.single;
      expect(plan.url, _link);
      expect(plan.headers, fireplayerMediaHeaders(_fire));
      expect(plan.subtitles, _subs);
      // Through the proxy, like the plan the resolver makes for this server.
      expect(plan.viaProxy, isTrue);
      expect(startAt, 42);
      // The switch is silent: native simply appears.
      expect(d.notices, isEmpty);

      // Nothing more is asked once native has the episode.
      async.elapse(s * 7);
      expect(asked, hasLength(1));

      // A failure is still recorded against the server it was resolved from.
      platform.emitError(platform.lastId);
      async.flushMicrotasks();
      expect(d.nativeFailedServerIds, {'srv-1'});
      expect(d.activeSurface, same(d.web));
    });
  });

  test('the switch starts where the web playhead is by then', () {
    fakeAsync((async) {
      final (d, _) = driver(async, (_) async => _link);
      d.showPlan(_retryable, serverId: 'srv-1');
      d.web.playhead = 7;
      async.elapse(s * 4);
      expect(d.built.single.$2, 7);
    });
  });

  test('a host still out of reach is asked five times, then left alone', () {
    fakeAsync((async) {
      final (d, asked) = driver(async, (_) async => throw _unreachable());
      d.showPlan(_retryable, serverId: 'srv-1');
      async.elapse(longAfter);

      // 3, then 6, 12, 20 and 30 s after the attempt before.
      expect(asked, [s * 3, s * 9, s * 21, s * 41, s * 71]);
      expect(d.nativePlayer.value, isNull);
      expect(d.activeSurface, same(d.web));
      expect(d.built, isEmpty);
      expect(d.notices, isEmpty);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('a lookup that never answers is given 8 s, then the next wait begins',
      () {
    fakeAsync((async) {
      final (d, asked) =
          driver(async, (_) => Completer<String?>().future);
      d.showPlan(_retryable, serverId: 'srv-1');
      async.elapse(s * 18);
      // 3 s, then 8 s unanswered and the 6 s wait.
      expect(asked, [s * 3, s * 17]);
    });
  });

  test('the network coming back on the third attempt plays natively', () {
    fakeAsync((async) {
      final (d, asked) = driver(async,
          (attempt) async => attempt < 3 ? throw _unreachable() : _link);
      d.showPlan(_retryable, serverId: 'srv-1');
      async.elapse(s * 20);
      expect(d.nativePlayer.value, isNull);
      async.elapse(s * 2);
      expect(asked, [s * 3, s * 9, s * 21]);
      expect(d.nativePlayer.value, isNotNull);
      expect(d.built.single.$1.url, _link);

      async.elapse(s * 7);
      expect(asked, hasLength(3));
    });
  });

  test('a host that answers without a link ends the retries', () {
    fakeAsync((async) {
      final (d, asked) = driver(async, (_) async => null);
      d.showPlan(_retryable, serverId: 'srv-1');
      async.elapse(longAfter);
      expect(asked, [s * 3]);
      expect(d.nativePlayer.value, isNull);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('a host that refuses ends the retries', () {
    fakeAsync((async) {
      final (d, asked) = driver(
          async,
          (attempt) async =>
              attempt == 1 ? throw _unreachable() : throw _refused(403));
      d.showPlan(_retryable, serverId: 'srv-1');
      async.elapse(longAfter);
      expect(asked, [s * 3, s * 9]);
      expect(d.nativePlayer.value, isNull);
    });
  });

  test('a web plan that is not retryable is never asked again', () {
    fakeAsync((async) {
      final (d, asked) = driver(async, (_) async => _link);
      d.showPlan(const WebPlan(_fire), serverId: 'srv-1');
      async.elapse(longAfter);
      expect(asked, isEmpty);
      expect(d.nativePlayer.value, isNull);
      expect(async.pendingTimers, isEmpty);
    });
  });

  group('the retries stop for good', () {
    test('once the web player has started playing', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s);
        d.onWebProgress(); // the web <video> reported its position
        expect(async.pendingTimers, isEmpty);
        async.elapse(longAfter);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, isNull);
      });
    });

    test('when the web player starts playing while a lookup is out', () {
      fakeAsync((async) {
        final answer = Completer<String?>();
        final (d, asked) = driver(async, (_) => answer.future);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s * 4);
        expect(asked, hasLength(1));

        d.onWebProgress();
        answer.complete(_link);
        async.elapse(longAfter);

        // The video that is already playing is not taken away.
        expect(d.nativePlayer.value, isNull);
        expect(d.activeSurface, same(d.web));
        expect(d.leftWeb, 0);
        expect(asked, hasLength(1));
      });
    });

    test('when another plan is shown (another server or episode)', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s);
        d.showPlan(const WebPlan('https://abyss.example/e/x'),
            serverId: 'srv-2');
        expect(async.pendingTimers, isEmpty);
        async.elapse(longAfter);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, isNull);
      });
    });

    test('when the plan request changed before an attempt', () {
      fakeAsync((async) {
        var current = true;
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1', stillCurrent: () => current);
        async.elapse(s);
        current = false;
        async.elapse(s * 3);
        // Current again later: the retries were stopped, not paused.
        current = true;
        async.elapse(longAfter);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, isNull);
      });
    });

    test('when the plan request changed while a lookup is out', () {
      fakeAsync((async) {
        var current = true;
        final answer = Completer<String?>();
        final (d, asked) = driver(async, (_) => answer.future);
        d.showPlan(_retryable, serverId: 'srv-1', stillCurrent: () => current);
        async.elapse(s * 4);
        expect(asked, hasLength(1));

        current = false;
        answer.complete(_link);
        async.elapse(longAfter);
        expect(d.nativePlayer.value, isNull);
        expect(d.leftWeb, 0);
        expect(asked, hasLength(1));
      });
    });

    test('when the viewer chose the web player', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s);
        d.wantsNative = false;
        async.elapse(s * 3);
        d.wantsNative = true;
        async.elapse(longAfter);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, isNull);
      });
    });

    test('when the viewer chose the web player while a lookup is out', () {
      fakeAsync((async) {
        final answer = Completer<String?>();
        final (d, asked) = driver(async, (_) => answer.future);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s * 4);
        d.wantsNative = false;
        answer.complete(_link);
        async.elapse(longAfter);
        expect(d.nativePlayer.value, isNull);
        expect(asked, hasLength(1));
      });
    });

    test("when the server's native stream has already failed", () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1');
        d.nativeFailedServerIds.add('srv-1');
        async.elapse(longAfter);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, isNull);
      });
    });

    test('when a native player is already showing', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1');
        final other = d.createNativePlayer(
            const NativePlan('https://cdn.example/other.m3u8', {}, []),
            startAt: 0,
            onFailed: () {});
        d.nativePlayer.value = other;
        async.elapse(s * 4);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, same(other));
        expect(d.built, hasLength(1));
        unawaited(other.dispose());
        async.flushMicrotasks();
      });
    });

    test('when the player is released (the page closing)', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s);
        expect(async.pendingTimers, hasLength(1));

        d.releaseNativePlayer();
        expect(async.pendingTimers, isEmpty);
        async.elapse(longAfter);
        expect(asked, isEmpty);
      });
    });

    test('when the player is released while a lookup is out', () {
      fakeAsync((async) {
        final answer = Completer<String?>();
        final (d, asked) = driver(async, (_) => answer.future);
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(s * 4);
        expect(asked, hasLength(1));

        d.releaseNativePlayer();
        answer.complete(_link);
        async.elapse(longAfter);
        expect(d.nativePlayer.value, isNull);
        expect(d.leftWeb, 0);
        expect(asked, hasLength(1));
      });
    });
  });

  // Ported from NooN (phone, 2026-12-15, Naruto Shippuden E68): the menu's
  // "Switch to built-in player" lookup went unanswered for its whole 8 s, the
  // web player came back with "Playing in the web player", and the retries it
  // handed over to ended at the web player's next progress report -- so the
  // viewer's choice was dropped without a word.
  group('"Switch to built-in player" with the host out of reach', () {
    test('still asked while the web player plays', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1', viewerAsked: true);
        d.noticeViewerAskedNative();
        expect(d.notices, [kNativeRetryingNotice]);
        d.web.playhead = 30;
        d.onWebProgress(positionSeconds: 30);
        async.elapse(s * 4);
        expect(asked, hasLength(1));
        expect(d.built.single.$2, 30);
        expect(d.activeSurface, same(d.nativePlayer.value));
        expect(d.notices, [kNativeRetryingNotice]);
      });
    });

    test('asked again and never answered: the viewer is told it gave up', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => throw _unreachable());
        d.showPlan(_retryable, serverId: 'srv-1', viewerAsked: true);
        d.noticeViewerAskedNative();
        d.onWebProgress(positionSeconds: 12);
        async.elapse(longAfter);
        expect(asked, hasLength(kNativeRetryDelays.length));
        expect(d.built, isEmpty);
        expect(d.notices, [kNativeRetryingNotice, kNativeFallbackNotice]);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a host that then answers without a link: told it gave up', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => null);
        d.showPlan(_retryable, serverId: 'srv-1', viewerAsked: true);
        d.noticeViewerAskedNative();
        async.elapse(longAfter);
        expect(asked, [s * 3]);
        expect(d.notices, [kNativeRetryingNotice, kNativeFallbackNotice]);
      });
    });

    test('a web plan with nothing to retry: the web player stays', () {
      fakeAsync((async) {
        final (d, _) = driver(async, (_) async => _link);
        d.showPlan(const WebPlan(_fire), serverId: 'srv-1', viewerAsked: true);
        d.noticeViewerAskedNative();
        expect(d.notices, [kNativeFallbackNotice]);
      });
    });

    test('a native plan: no notice', () {
      fakeAsync((async) {
        final (d, _) = driver(async, (_) async => _link);
        d.showPlan(
            NativePlan(_link, fireplayerMediaHeaders(_fire), const []),
            serverId: 'srv-1',
            viewerAsked: true);
        d.noticeViewerAskedNative();
        expect(d.notices, isEmpty);
        unawaited(d.nativePlayer.value?.dispose());
        async.flushMicrotasks();
      });
    });

    test('still ends on another server or episode', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => _link);
        d.showPlan(_retryable, serverId: 'srv-1', viewerAsked: true);
        d.showPlan(const WebPlan('https://abyss.example/e/x'),
            serverId: 'srv-2');
        async.elapse(longAfter);
        expect(asked, isEmpty);
        expect(d.nativePlayer.value, isNull);
      });
    });

    test('retries nobody asked for still end silently', () {
      fakeAsync((async) {
        final (d, asked) = driver(async, (_) async => throw _unreachable());
        d.showPlan(_retryable, serverId: 'srv-1');
        async.elapse(longAfter);
        expect(asked, hasLength(kNativeRetryDelays.length));
        expect(d.notices, isEmpty);
      });
    });
  });

  // What a reload of the web player asks before resolving the server again.
  group('canRetryNative', () {
    test('a fireplayer server the viewer still wants natively', () {
      expect(_Driver().canRetryNative(_fire, 'srv-1'), isTrue);
    });

    test('not an embed with no direct stream', () {
      expect(_Driver().canRetryNative('https://abyss.example/e/x', 'srv-1'),
          isFalse);
    });

    test('not when the viewer chose the web player', () {
      final d = _Driver()..wantsNative = false;
      expect(d.canRetryNative(_fire, 'srv-1'), isFalse);
    });

    test('not when its native stream already failed', () {
      final d = _Driver()..nativeFailedServerIds.add('srv-1');
      expect(d.canRetryNative(_fire, 'srv-1'), isFalse);
      expect(d.canRetryNative(_fire, 'srv-2'), isTrue);
    });
  });
}
