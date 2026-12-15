import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_surface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// Records every call the native player makes into the watch page.
class _Host {
  final progress = <(double, double?)>[];
  final states = <bool>[];
  var finished = 0;
  var autoSkip = false;
  final skipped = <String>[];
  var failed = 0;

  NativePlaybackHost get host => NativePlaybackHost(
        updateWatchProgress: (f, {positionSeconds}) =>
            progress.add((f, positionSeconds)),
        onPlaybackStateChanged: states.add,
        onEpisodeFinished: () => finished++,
        autoSkip: () => autoSkip,
        noteAutoSkipped: skipped.add,
        onFailed: () => failed++,
      );
}

class _WebSurface implements PlaybackSurface {
  bool seekable = false;
  final seeks = <int>[];

  @override
  int? get playheadSeconds => null;
  @override
  bool get paused => false;
  @override
  bool get canSeek => seekable;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(int seconds) async => seeks.add(seconds);
}

/// The watch controller's native/web switching, without the watch controller
/// (its Get.find field initialisers make it unconstructable in a test).
class _Driver with PlaybackSurfaceDriver, NativePlaybackDriver {
  _Driver(this.factory);

  final NativePlaybackController Function(
      NativePlan plan, int startAt, void Function() onFailed) factory;

  final web = _WebSurface();
  final notices = <String>[];

  @override
  PlaybackSurface? activeSurface;

  @override
  PlaybackSurface get webSurface => web;

  @override
  void showPlaybackNotice(String message) => notices.add(message);

  @override
  bool get viewerWantsNative => true;

  @override
  void leaveWebForNative() {}

  @override
  NativePlaybackController createNativePlayer(NativePlan plan,
          {required int startAt, required void Function() onFailed}) =>
      factory(plan, startAt, onFailed);
}

const _master = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080
1080/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1000000,RESOLUTION=854x480
480/index.m3u8
''';

const _plan = NativePlan(
  'https://cdn.example/stream/master.m3u8',
  {'Referer': 'https://megaplay.buzz/'},
  [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeVideoPlatform platform;
  late _Host host;

  setUp(() {
    // Release at once: there are no frames under fake_async.
    afterNextFrame = (action) => action();
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    host = _Host();
  });

  NativePlaybackController build({
    NativePlan plan = _plan,
    int startAt = 0,
    SkipRange? intro,
    SkipRange? outro,
    void Function()? onFailed,
  }) {
    final h = host.host;
    return NativePlaybackController(
      plan: plan,
      host: onFailed == null
          ? h
          : NativePlaybackHost(
              updateWatchProgress: h.updateWatchProgress,
              onPlaybackStateChanged: h.onPlaybackStateChanged,
              onEpisodeFinished: h.onEpisodeFinished,
              autoSkip: h.autoSkip,
              noteAutoSkipped: h.noteAutoSkipped,
              onFailed: onFailed,
            ),
      intro: intro,
      outro: outro,
      startAt: startAt,
      fetchText: (uri, headers) async => _master,
    );
  }

  _Driver driver() => _Driver((plan, startAt, onFailed) =>
      build(plan: plan, startAt: startAt, onFailed: onFailed));

  test('init error falls back to the web surface, with the notice', () {
    fakeAsync((async) {
      final d = driver();
      d.showPlan(_plan);
      async.flushMicrotasks();
      expect(d.activeSurface, isA<NativePlaybackController>());
      expect(d.nativePlayer.value, isNotNull);

      platform.emitError(platform.lastId);
      async.flushMicrotasks();

      expect(d.activeSurface, same(d.web));
      expect(d.nativePlayer.value, isNull);
      expect(d.notices,
          ["Playing in the web player — this server's stream didn't load"]);
      expect(platform.disposed, contains(0));
    });
  });

  test('no first frame within 8 s falls back the same way', () {
    fakeAsync((async) {
      final d = driver();
      d.showPlan(_plan);
      async.elapse(const Duration(milliseconds: 7900));
      expect(d.activeSurface, isA<NativePlaybackController>());
      expect(d.notices, isEmpty);

      async.elapse(const Duration(milliseconds: 200));
      expect(d.activeSurface, same(d.web));
      expect(d.nativePlayer.value, isNull);
      expect(d.notices,
          ["Playing in the web player — this server's stream didn't load"]);
    });
  });

  test('a web plan shows the web surface and no native player', () {
    fakeAsync((async) {
      final d = driver();
      d.showPlan(const WebPlan('https://embed.example/e/1'));
      async.flushMicrotasks();
      expect(d.activeSurface, same(d.web));
      expect(d.nativePlayer.value, isNull);
      expect(d.notices, isEmpty);
    });
  });

  test('playing at 100 s of 1400 reports progress within 1 s', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build();
      c.start();
      async.flushMicrotasks();
      platform.positions[platform.lastId] = const Duration(seconds: 100);
      async.elapse(const Duration(seconds: 1));
      expect(host.progress, contains((100 / 1400, 100.0)));
      expect(host.failed, 0);
      // First frame seen: the watchdog never fires.
      async.elapse(const Duration(seconds: 10));
      expect(host.failed, 0);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('resume seeks to the saved position once initialised', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build(startAt: 321);
      c.start();
      async.flushMicrotasks();
      expect(platform.seeks, contains((0, const Duration(seconds: 321))));
      c.dispose();
      async.flushMicrotasks();
    });
  });

  group('a seek from outside while the stream is still loading', () {
    // A watch party following its host, or a gesture, in the part of a load
    // where the player is ready and its audio tracks are still being read.
    late Completer<void> listing;
    late NativePlaybackController c;

    /// Resumes at 10:00 and stops where the audio tracks are asked for.
    void startUntilTheTracks(FakeAsync async) {
      platform
        ..autoInitDuration = const Duration(seconds: 1400)
        ..audioSupported = true;
      listing = platform.audioTracksGate = Completer<void>();
      c = build(startAt: 600);
      c.start();
      async.flushMicrotasks();
      expect(platform.audioTrackRequests, 1);
      expect(platform.seeks, [(0, const Duration(seconds: 600))]);
    }

    void startAndSeek(FakeAsync async, {int to = 300}) {
      startUntilTheTracks(async);

      c.seekTo(to);
      async.flushMicrotasks();
      listing.complete();
      async.flushMicrotasks();
    }

    /// Past the first-frame window, with the playhead left where it is.
    void waitForAFrame(FakeAsync async) =>
        async.elapse(kFirstFrameTimeout + const Duration(seconds: 1));

    test('wins over the resume position', () {
      fakeAsync((async) {
        startAndSeek(async);

        expect(platform.seeks.last, (0, const Duration(seconds: 300)));
        expect(c.playheadSeconds, 300);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('and playing on from there counts as the first frame', () {
      fakeAsync((async) {
        startAndSeek(async);
        expect(platform.positions[0], const Duration(seconds: 300));

        platform.positions[0] = const Duration(seconds: 302);
        async.elapse(const Duration(seconds: 10));

        // Not a stream that never drew: no web player.
        expect(host.failed, 0);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('back, then nothing drawn: still the web player', () {
      fakeAsync((async) {
        startAndSeek(async);
        expect(platform.positions[0], const Duration(seconds: 300));

        waitForAFrame(async);

        expect(host.failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'back, answered only after the stream was told to play, then nothing '
        'drawn: still the web player', () {
      fakeAsync((async) {
        startUntilTheTracks(async);
        final answer = platform.seekGate = Completer<void>();
        c.seekTo(300);
        async.flushMicrotasks();
        expect(platform.seeks.last, (0, const Duration(seconds: 300)));

        // The rest of the load runs with the playhead still at 10:00.
        listing.complete();
        async.flushMicrotasks();
        expect(platform.order, contains('play 0'));
        expect(platform.positions[0], const Duration(seconds: 600));
        async.elapse(const Duration(seconds: 1));

        answer.complete();
        async.flushMicrotasks();
        expect(platform.positions[0], const Duration(seconds: 300));
        waitForAFrame(async);

        expect(host.failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        "back, while the load's own seek is unanswered, then nothing drawn: "
        'still the web player', () {
      fakeAsync((async) {
        platform.autoInitDuration = const Duration(seconds: 1400);
        final answer = platform.seekGate = Completer<void>();
        c = build(startAt: 600);
        c.start();
        async.flushMicrotasks();
        expect(platform.seeks, [(0, const Duration(seconds: 600))]);
        expect(platform.positions[0], Duration.zero);

        c.seekTo(300);
        async.flushMicrotasks();
        answer.complete();
        async.flushMicrotasks();
        expect(platform.seeks.last, (0, const Duration(seconds: 300)));
        expect(platform.positions[0], const Duration(seconds: 300));
        expect(platform.order, contains('play 0'));
        waitForAFrame(async);

        expect(host.failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('forward, then nothing drawn: still the web player', () {
      fakeAsync((async) {
        startAndSeek(async, to: 900);
        expect(platform.positions[0], const Duration(seconds: 900));

        waitForAFrame(async);

        expect(host.failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('forward, and playing on from there counts as the first frame', () {
      fakeAsync((async) {
        startAndSeek(async, to: 900);

        platform.positions[0] = const Duration(seconds: 902);
        waitForAFrame(async);

        expect(host.failed, 0);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'to the very end, where the player starts over: playing on from '
        '0:00 is not a stream that failed', () {
      fakeAsync((async) {
        // The player stops the seek at the end (23:20), and a play from
        // there goes back to the start.
        startAndSeek(async, to: 5000);
        expect(platform.seeks.sublist(1), [
          (0, const Duration(seconds: 1400)),
          (0, Duration.zero),
        ]);
        expect(host.finished, 1);

        platform.positions[0] = const Duration(seconds: 2);
        waitForAFrame(async);

        expect(host.failed, 0);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'back and then forward, both unanswered, then nothing drawn: still '
        'the web player', () {
      fakeAsync((async) {
        startUntilTheTracks(async);
        final answer = platform.seekGate = Completer<void>();
        c.seekTo(300);
        c.seekTo(900);
        async.flushMicrotasks();
        answer.complete();
        async.flushMicrotasks();
        expect(platform.positions[0], const Duration(seconds: 900));
        listing.complete();
        async.flushMicrotasks();

        waitForAFrame(async);

        expect(host.failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('forward and then back, and playing on from there is the first frame',
        () {
      fakeAsync((async) {
        startUntilTheTracks(async);
        final answer = platform.seekGate = Completer<void>();
        c.seekTo(900);
        c.seekTo(300);
        async.flushMicrotasks();
        answer.complete();
        listing.complete();
        async.flushMicrotasks();
        expect(platform.positions[0], const Duration(seconds: 300));

        platform.positions[0] = const Duration(seconds: 302);
        waitForAFrame(async);

        expect(host.failed, 0);
        c.dispose();
        async.flushMicrotasks();
      });
    });
  });

  group('an intro at 0:00 skipped by itself, before anything is drawn', () {
    // The skip is a seek sent while the player is still being made ready.
    NativePlaybackController start(FakeAsync async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      host.autoSkip = true;
      final c = build(intro: const SkipRange(0, 90));
      c.start();
      async.flushMicrotasks();
      expect(platform.seeks, [(0, const Duration(seconds: 90))]);
      expect(host.skipped, ['Skip intro']);
      return c;
    }

    test('then nothing drawn: still the web player', () {
      fakeAsync((async) {
        final c = start(async);

        async.elapse(kFirstFrameTimeout + const Duration(seconds: 1));

        expect(host.failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('and playing on from its end counts as the first frame', () {
      fakeAsync((async) {
        final c = start(async);

        platform.positions[0] = const Duration(seconds: 92);
        async.elapse(kFirstFrameTimeout + const Duration(seconds: 1));

        expect(host.failed, 0);
        c.dispose();
        async.flushMicrotasks();
      });
    });
  });

  test('entering the intro with auto-skip on seeks to its end and says so', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      host.autoSkip = true;
      final c = build(intro: const SkipRange(89, 176));
      c.start();
      async.flushMicrotasks();
      platform.positions[platform.lastId] = const Duration(seconds: 90);
      async.elapse(const Duration(seconds: 1));
      expect(platform.seeks, contains((0, const Duration(seconds: 176))));
      expect(host.skipped, ['Skip intro']);
      // Once per range: seeking back into it does not skip again.
      platform.positions[platform.lastId] = const Duration(seconds: 100);
      async.elapse(const Duration(seconds: 1));
      expect(host.skipped, ['Skip intro']);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('inside the intro with auto-skip off offers the button only', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build(intro: const SkipRange(89, 176));
      c.start();
      async.flushMicrotasks();
      platform.positions[platform.lastId] = const Duration(seconds: 90);
      async.elapse(const Duration(seconds: 1));
      expect(c.skipLabel.value, 'Skip intro');
      expect(host.skipped, isEmpty);
      c.skip();
      async.flushMicrotasks();
      expect(platform.seeks, contains((0, const Duration(seconds: 176))));
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('a completed event calls onEpisodeFinished once', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build();
      c.start();
      async.flushMicrotasks();
      platform.positions[platform.lastId] = const Duration(seconds: 5);
      async.elapse(const Duration(seconds: 1));
      platform.emitCompleted(platform.lastId);
      async.elapse(const Duration(seconds: 3));
      expect(host.finished, 1);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('pause and play are reported once per change', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build();
      c.start();
      async.flushMicrotasks();
      platform.positions[platform.lastId] = const Duration(seconds: 5);
      async.elapse(const Duration(seconds: 1));
      c.pause();
      async.elapse(const Duration(seconds: 3));
      c.play();
      async.elapse(const Duration(seconds: 1));
      expect(host.states, [false, true, false]);
      expect(c.paused, isFalse);
      expect(c.canSeek, isTrue);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test(
      'choosing 720p re-creates the player on that variant at the same '
      'position', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build();
      c.start();
      async.flushMicrotasks();
      expect(c.qualities, ['Auto', '1080p', '720p', '480p']);
      platform.positions[0] = const Duration(seconds: 300);
      async.elapse(const Duration(seconds: 1));

      c.selectQuality('720p');
      async.flushMicrotasks();

      expect(platform.created, hasLength(2));
      expect(platform.created.last.uri,
          'https://cdn.example/stream/720/index.m3u8');
      expect(platform.created.last.httpHeaders,
          {'Referer': 'https://megaplay.buzz/'});
      expect(platform.seeks, contains((1, const Duration(seconds: 300))));
      expect(platform.disposed, contains(0));
      expect(c.quality.value, '720p');
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('initialised but the playhead never moves: falls back after 8 s', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build();
      c.start();
      async.elapse(const Duration(milliseconds: 7900));
      expect(host.failed, 0);
      async.elapse(const Duration(milliseconds: 200));
      expect(host.failed, 1);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('a failure is remembered against the server the plan came from', () {
    fakeAsync((async) {
      final d = driver();
      d.showPlan(_plan, serverId: 'anikoto-hd-1-sub');
      async.flushMicrotasks();
      expect(d.nativeFailedServerIds, isEmpty);
      platform.emitError(platform.lastId);
      async.flushMicrotasks();
      expect(d.nativeFailedServerIds, {'anikoto-hd-1-sub'});
    });
  });

  test('a fatal error after playback started reports failure once', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final c = build();
      c.start();
      async.flushMicrotasks();
      platform.positions[0] = const Duration(seconds: 5);
      async.elapse(const Duration(seconds: 1));
      platform.emitError(0);
      async.elapse(const Duration(seconds: 10));
      expect(host.failed, 1);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  test('mid-episode fallback resumes the web player at the playhead, once', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final d = driver();
      d.showPlan(_plan);
      async.flushMicrotasks();
      platform.positions[0] = const Duration(seconds: 300);
      async.elapse(const Duration(seconds: 1));
      platform.emitError(0);
      async.flushMicrotasks();
      expect(d.activeSurface, same(d.web));

      // Not seekable yet (still loading): keep waiting.
      d.onWebProgress();
      expect(d.web.seeks, isEmpty);
      d.web.seekable = true;
      d.onWebProgress();
      expect(d.web.seeks, [300]);
      d.onWebProgress();
      expect(d.web.seeks, [300]);
    });
  });

  test('fallback in the first 5 s does not seek the web player', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final d = driver();
      d.showPlan(_plan);
      async.flushMicrotasks();
      platform.positions[0] = const Duration(seconds: 3);
      async.elapse(const Duration(seconds: 1));
      platform.emitError(0);
      async.flushMicrotasks();
      d.web.seekable = true;
      d.onWebProgress();
      expect(d.web.seeks, isEmpty);
    });
  });

  test('switching to web by hand resumes at the given playhead', () {
    fakeAsync((async) {
      platform.autoInitDuration = const Duration(seconds: 1400);
      final d = driver();
      d.showPlan(_plan);
      async.flushMicrotasks();
      d.resumeWebAt(420);
      d.releaseNativePlayer();
      async.flushMicrotasks();
      d.web.seekable = true;
      d.onWebProgress();
      expect(d.web.seeks, [420]);
      // A new plan forgets it.
      d.resumeWebAt(500);
      d.showPlan(const WebPlan('https://embed.example/e/2'));
      d.onWebProgress();
      expect(d.web.seeks, [420]);
    });
  });

  test('the first-frame watchdog pauses in the background, fresh window back',
      () {
    fakeAsync((async) {
      final binding = TestWidgetsFlutterBinding.instance;
      final c = build();
      c.start();
      async.elapse(const Duration(seconds: 5));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      async.elapse(const Duration(seconds: 30));
      expect(host.failed, 0);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      async.elapse(const Duration(milliseconds: 7900));
      expect(host.failed, 0);
      async.elapse(const Duration(milliseconds: 200));
      expect(host.failed, 1);
      c.dispose();
      async.flushMicrotasks();
    });
  });

  // Owner report 2026-12-15: in landscape fullscreen, "Switch to web player"
  // left the web player still. The page was only ever told autoPlay=1, and
  // JW Player on a phone autostarts only once it is reported viewable; the
  // resume seek waited for a timeupdate, which an unstarted video never
  // sends. Now a handover is pending until the page reports progress, and
  // the view injects webHandoverJs (which presses play at the second) while
  // it is.
  group('handing over to the web player', () {
    test('by hand: pending at the native second until the page plays', () {
      fakeAsync((async) {
        platform.autoInitDuration = const Duration(seconds: 1400);
        final d = driver();
        d.showPlan(_plan);
        async.flushMicrotasks();
        expect(d.pendingWebHandover, isNull, reason: 'native on screen');
        d.releaseNativePlayer();
        d.handOverToWeb(754);
        expect(d.pendingWebHandover, 754);

        // The page started at 754 (the script did it): no second seek.
        d.web.seekable = true;
        d.onWebProgress(positionSeconds: 754.4);
        expect(d.pendingWebHandover, isNull);
        expect(d.web.seeks, isEmpty);
      });
    });

    test('the page started on its own at 0:00: it is still seeked there', () {
      final d = driver();
      d.activeSurface = d.web;
      d.handOverToWeb(754);
      d.web.seekable = true;
      d.onWebProgress(positionSeconds: 0.2);
      expect(d.web.seeks, [754]);
      expect(d.pendingWebHandover, isNull);
    });

    test('early in the episode: started, but not seeked', () {
      final d = driver();
      d.activeSurface = d.web;
      d.handOverToWeb(2);
      expect(d.pendingWebHandover, 2);
      d.web.seekable = true;
      d.onWebProgress(positionSeconds: 0.5);
      expect(d.web.seeks, isEmpty);
      expect(d.pendingWebHandover, isNull);
    });

    test('a native player that fails mid-episode hands over the same way', () {
      fakeAsync((async) {
        platform.autoInitDuration = const Duration(seconds: 1400);
        final d = driver();
        d.showPlan(_plan);
        async.flushMicrotasks();
        platform.positions[0] = const Duration(seconds: 300);
        async.elapse(const Duration(seconds: 1));
        platform.emitError(0);
        async.flushMicrotasks();
        expect(d.activeSurface, same(d.web));
        expect(d.pendingWebHandover, 300);
      });
    });

    test('a new plan or a new episode forgets it', () {
      fakeAsync((async) {
        platform.autoInitDuration = const Duration(seconds: 1400);
        final d = driver();
        d.handOverToWeb(500);
        d.cancelWebResume();
        expect(d.pendingWebHandover, isNull);
        d.handOverToWeb(500);
        d.showPlan(_plan);
        async.flushMicrotasks();
        expect(d.pendingWebHandover, isNull);
        d.releaseNativePlayer();
      });
    });
  });
}
