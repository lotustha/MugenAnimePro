import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_scrubber.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// Stands in for the watch page: records what the overlay asks of it.
class _FakeHost {
  var backs = 0;
  var fullscreenToggles = 0;

  NativePlayerHostUi ui({bool fullscreen = false}) => NativePlayerHostUi(
        title: 'Cyborg 009',
        episodeLine:
            formatEpisodeLine(Episode(order: 1, title: 'Nora Inu "G"')),
        onBack: () => backs++,
        fullscreen: fullscreen,
        onToggleFullscreen: () => fullscreenToggles++,
      );
}

void main() {
  late FakeVideoPlatform platform;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() {
    afterNextFrame = (action) => action();
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
  });

  group('formatEpisodeLine', () {
    test('order and title', () {
      expect(formatEpisodeLine(Episode(order: 1, title: 'Nora Inu "G"')),
          'E1 · Nora Inu "G"');
    });
    test('title omitted when empty or only the number', () {
      expect(formatEpisodeLine(Episode(order: 5, title: '')), 'E5');
      expect(formatEpisodeLine(Episode(order: 5)), 'E5');
      expect(formatEpisodeLine(Episode(order: 5, title: 'Episode 5')), 'E5');
      expect(formatEpisodeLine(Episode(order: 5, title: '5')), 'E5');
    });
    test('null without an episode or its order', () {
      expect(formatEpisodeLine(null), isNull);
      expect(formatEpisodeLine(Episode(title: 'Pilot')), isNull);
    });
  });

  Future<NativePlaybackController> start(WidgetTester tester,
          {SkipRange? intro}) async =>
      (await tester.runAsync(() => startNativePlayer(platform, intro: intro)))!;

  Future<void> pumpView(
    WidgetTester tester,
    NativePlaybackController c,
    NativePlayerHostUi ui, {
    bool visible = true,
    Size size = const Size(360, 202),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NativePlayerView(
          player: c,
          hostUi: ui,
          controlsVisible: visible.obs,
          onToggleControls: () {},
          onInteract: () {},
        ),
      ),
    ));
    await tester.pump();
  }

  Duration lastSeek() => platform.seeks.last.$2;

  testWidgets('top bar and times', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    expect(find.text('Cyborg 009'), findsOneWidget);
    expect(find.text('E1 · Nora Inu "G"'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('23:20'), findsOneWidget);
    expect(find.byType(PlayerScrubber), findsOneWidget);
    // Every option is a button of its own: no settings menu.
    expect(find.byTooltip('Player settings'), findsNothing);
    expect(find.byTooltip('Speed'), findsOneWidget);
    expect(find.byTooltip('Quality'), findsOneWidget);
    // No tracks, no Subtitles button.
    expect(find.byTooltip('Subtitles'), findsNothing);
  });

  testWidgets('forward and back 10 seconds', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    await tester.tap(find.byTooltip('Forward 10 seconds'));
    await tester.pump();
    expect(lastSeek(), const Duration(seconds: 10));
    await c.seekTo(0);
    await tester.pump();
    final before = platform.seeks.length;
    await tester.tap(find.byTooltip('Back 10 seconds'));
    await tester.pump();
    expect(platform.seeks.length, before + 1);
    expect(lastSeek(), Duration.zero);
  });

  testWidgets('back calls the host once', (tester) async {
    final host = _FakeHost();
    final c = await start(tester);
    await pumpView(tester, c, host.ui());
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    expect(host.backs, 1);
  });

  testWidgets('fullscreen button follows the host', (tester) async {
    final host = _FakeHost();
    final c = await start(tester);
    await pumpView(tester, c, host.ui());
    expect(find.bySemanticsLabel('Fullscreen'), findsOneWidget);
    await tester.tap(find.byTooltip('Fullscreen'));
    await tester.pump();
    expect(host.fullscreenToggles, 1);

    await pumpView(tester, c, host.ui(fullscreen: true),
        size: const Size(800, 360));
    expect(find.bySemanticsLabel('Exit fullscreen'), findsOneWidget);
    expect(find.bySemanticsLabel('Fullscreen'), findsNothing);
  });

  testWidgets('aspect button cycles Fit, Fill, Zoom, and says which',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    final handle = tester.ensureSemantics();
    final aspect = find.byKey(const ValueKey('control-aspect'));
    expect(tester.getSemantics(aspect), isSemantics(label: 'Aspect', value: 'Fit'));
    for (final next in [VideoFit.fill, VideoFit.zoom, VideoFit.fit]) {
      await tester.tap(find.byTooltip('Aspect'));
      await tester.pump();
      expect(c.fit.value, next);
      expect(tester.getSemantics(aspect),
          isSemantics(label: 'Aspect', value: next.label));
    }
    handle.dispose();
  });

  testWidgets('speed: a badge once it is not 1x', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    expect(find.text('1×'), findsNothing);
    await tester.runAsync(() => c.setSpeed(1.5));
    await tester.pump();
    expect(find.text('1.5×'), findsOneWidget);
  });

  testWidgets('lock hides everything but Unlock', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    await tester.tap(find.byTooltip('Lock controls'));
    await tester.pump();
    expect(c.locked.value, isTrue);
    expect(find.text('Cyborg 009'), findsNothing);
    expect(find.byTooltip('Forward 10 seconds'), findsNothing);
    expect(find.byType(PlayerScrubber), findsNothing);
    expect(find.byTooltip('Unlock controls'), findsOneWidget);
    expect(find.text('Controls locked'), findsOneWidget);

    // The pill goes after a second.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Controls locked'), findsNothing);

    await tester.tap(find.byTooltip('Unlock controls'));
    await tester.pump();
    expect(c.locked.value, isFalse);
    expect(find.text('Cyborg 009'), findsOneWidget);
    expect(find.byTooltip('Forward 10 seconds'), findsOneWidget);
    expect(find.byType(PlayerScrubber), findsOneWidget);
  });

  testWidgets('Skip intro pill seeks past the intro', (tester) async {
    final c = await start(tester, intro: const SkipRange(90, 176));
    await pumpView(tester, c, _FakeHost().ui());
    await tester.runAsync(() => c.seekTo(100));
    await tester.pump();
    expect(find.text('Skip intro'), findsOneWidget);
    await tester.tap(find.text('Skip intro'));
    await tester.pump();
    expect(lastSeek(), const Duration(seconds: 176));
  });

  testWidgets('not started: a white 2 dp ring and the top bar', (tester) async {
    final c = NativePlaybackController(
      plan: const NativePlan('https://cdn.example/stream/master.m3u8', {}, []),
      host: NativePlaybackHost(
        updateWatchProgress: (f, {positionSeconds}) {},
        onPlaybackStateChanged: (_) {},
        onEpisodeFinished: () {},
        autoSkip: () => false,
        noteAutoSkipped: (_) {},
        onFailed: () {},
      ),
      fetchText: (uri, headers) async => kFakeMaster,
    );
    addTearDown(c.dispose);
    await pumpView(tester, c, _FakeHost().ui(), visible: false);
    final ring = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator));
    expect(ring.color, Colors.white);
    expect(ring.strokeWidth, 2);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('buffering after init: ring in the centre circle',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    platform.streams[platform.lastId]!
        .add(VideoEvent(eventType: VideoEventType.bufferingStart));
    // The subscription lives in the real zone (started under runAsync).
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    final ring = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator));
    expect(ring.color, Colors.white);
    expect(ring.strokeWidth, 2);
  });

  /// "Switch to web player" is a button at the end of the top bar windowed
  /// AND fullscreen (no ⋮ menu any more), at a Galaxy S25's landscape size
  /// with its camera cutout on one side.
  for (final fullscreen in [false, true]) {
    testWidgets(
        'Switch to web player is in the top bar '
        '${fullscreen ? 'fullscreen' : 'windowed'}', (tester) async {
      var switched = 0;
      final c = await start(tester);
      final size =
          fullscreen ? const Size(891, 411) : const Size(411, 231);
      if (fullscreen) {
        tester.view.padding = const FakeViewPadding(left: 120);
        addTearDown(tester.view.resetPadding);
      }
      await pumpView(
        tester,
        c,
        NativePlayerHostUi(
          title: 'Death Note',
          onBack: () {},
          fullscreen: fullscreen,
          onToggleFullscreen: () {},
          onSwitchToWeb: () => switched++,
        ),
        size: size,
      );
      final web = find.byTooltip('Switch to web player');
      expect(web.hitTestable(), findsOneWidget);
      expect(find.byTooltip('More'), findsNothing);
      final rect = tester.getRect(web);
      expect(rect.right, lessThanOrEqualTo(size.width));
      await tester.tap(web);
      await tester.pump();
      expect(switched, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no web player button when the page offers none',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    expect(find.byTooltip('Switch to web player'), findsNothing);
  });

  // Kiro only: Previous episode lived in the ⋮ menu, which is gone; it is a
  // button beside Next ep now, upright and sideways, and gives its words up
  // first.
  for (final fullscreen in [false, true]) {
    testWidgets(
        'Prev ep sits beside Next ep '
        '${fullscreen ? 'fullscreen' : 'windowed'}', (tester) async {
      var previous = 0;
      final c = await start(tester);
      final size = fullscreen ? const Size(891, 411) : const Size(411, 231);
      await pumpView(
        tester,
        c,
        NativePlayerHostUi(
          title: 'Death Note',
          onBack: () {},
          fullscreen: fullscreen,
          onToggleFullscreen: () {},
          onNextEpisode: () {},
          onPreviousEpisode: () => previous++,
        ),
        size: size,
      );
      final prev = find.byTooltip('Previous episode');
      expect(prev.hitTestable(), findsOneWidget);
      expect(tester.getRect(prev).right,
          lessThanOrEqualTo(tester.getRect(find.byTooltip('Next episode')).left));
      await tester.tap(prev);
      await tester.pump();
      expect(previous, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no Prev ep button without a previous episode', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    expect(find.byTooltip('Previous episode'), findsNothing);
  });

  testWidgets('no overflow windowed or fullscreen', (tester) async {
    final c = await start(tester, intro: const SkipRange(0, 176));
    await pumpView(tester, c, _FakeHost().ui());
    expect(tester.takeException(), isNull);
    await pumpView(tester, c, _FakeHost().ui(fullscreen: true),
        size: const Size(800, 360));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bottom of the play circle toggles, it does not seek',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    expect(c.player.value!.value.isPlaying, isTrue);
    final seeks = platform.seeks.length;
    await tester.tapAt(tester.getBottomLeft(find.byTooltip('Pause')) +
        Offset(tester.getSize(find.byTooltip('Pause')).width / 2, -4));
    await tester.pump();
    expect(platform.seeks.length, seeks);
    expect(c.player.value!.value.isPlaying, isFalse);
  });

  for (final visible in [true, false]) {
    testWidgets(
        'skip pill clears Forward 10 at 360x202 '
        '(controls ${visible ? 'shown' : 'hidden'})', (tester) async {
      final c = await start(tester, intro: const SkipRange(90, 176));
      await pumpView(tester, c, _FakeHost().ui(), visible: visible);
      await tester.runAsync(() => c.seekTo(100));
      await tester.pump(const Duration(milliseconds: 300));
      final pill = tester.getRect(find.text('Skip intro'));
      final fwd = tester.getRect(find.byTooltip('Forward 10 seconds'));
      expect(pill.overlaps(fwd), isFalse, reason: '$pill vs $fwd');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('playing, buffering, controls hidden: one ring, no transport',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui(), visible: false);
    expect(c.player.value!.value.isPlaying, isTrue);
    platform.streams[platform.lastId]!
        .add(VideoEvent(eventType: VideoEventType.bufferingStart));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip('Forward 10 seconds').hitTestable(), findsNothing);
    expect(find.byTooltip('Pause').hitTestable(), findsNothing);
  });

  testWidgets('locked view: double tap does not seek', (tester) async {
    final c = await start(tester);
    await tester.runAsync(() => c.seekTo(100));
    await pumpView(tester, c, _FakeHost().ui());
    c.toggleLock();
    await tester.pump();
    final seeks = platform.seeks.length;
    const at = Offset(300, 100);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at);
    await tester.pump(const Duration(seconds: 1));
    expect(platform.seeks.length, seeks);
  });

  testWidgets('scrubber dragged to the end seeks a second short',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    await tester.dragFrom(
        tester.getCenter(find.byType(PlayerScrubber)), const Offset(600, 0));
    await tester.pump();
    expect(lastSeek(), const Duration(seconds: 1399));
  });

  testWidgets('Forward 10 near the end seeks a second short', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c, _FakeHost().ui());
    await tester.runAsync(() => c.seekTo(1395));
    await tester.pump();
    await tester.tap(find.byTooltip('Forward 10 seconds'));
    await tester.pump();
    expect(lastSeek(), const Duration(seconds: 1399));
  });
}
