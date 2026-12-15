import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_controls.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_scrubber.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// What a position report costs.
///
/// While it plays, video_player reports the position every 100 ms. The
/// overlay (top bar, transport, bottom bar: some hundreds of widgets, and two
/// text measurements) only shows whole seconds, so it is built again when
/// what it shows changes -- not ten times a second, least of all while it is
/// hidden. The scrubber alone follows every report, so the thumb and the
/// buffered mark move as smoothly as they did.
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

  NativePlayerHostUi ui({VoidCallback? onNext}) => NativePlayerHostUi(
        title: 'Cyborg 009',
        episodeLine: 'E1 · Nora Inu "G"',
        onBack: () {},
        fullscreen: false,
        onToggleFullscreen: () {},
        onNextEpisode: onNext,
      );

  Future<VideoPlayerController> pumpPlaying(
    WidgetTester tester, {
    required bool visible,
    Duration duration = const Duration(seconds: 1400),
    VoidCallback? onNext,
  }) async {
    final c = (await tester
        .runAsync(() => startNativePlayer(platform, duration: duration)))!;
    await tester.binding.setSurfaceSize(const Size(800, 450));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NativePlayerView(
          player: c,
          hostUi: ui(onNext: onNext),
          controlsVisible: visible.obs,
          onToggleControls: () {},
          onInteract: () {},
        ),
      ),
    ));
    await tester.pump();
    final video = c.player.value!;
    // Playing: paused, the controls stay up whatever the page asks.
    video.value = video.value.copyWith(isPlaying: true);
    await tester.pump();
    return video;
  }

  /// What video_player's 100 ms timer does.
  Future<void> report(
      WidgetTester tester, VideoPlayerController video, Duration at) async {
    video.value = video.value.copyWith(position: at);
    await tester.pump();
  }

  /// How often each widget type is built again while [body] runs.
  Future<Map<Type, int>> rebuilds(Future<void> Function() body) async {
    final counts = <Type, int>{};
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final type = element.widget.runtimeType;
      counts[type] = (counts[type] ?? 0) + 1;
    };
    try {
      await body();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    return counts;
  }

  Duration ms(int v) => Duration(milliseconds: v);

  testWidgets(
      'controls hidden: nine reports inside one second do not build the '
      'overlay; the tenth, a new second, builds it once', (tester) async {
    final video = await pumpPlaying(tester, visible: false);
    await report(tester, video, ms(100000));

    final within = await rebuilds(() async {
      for (var i = 1; i <= 9; i++) {
        await report(tester, video, ms(100000 + 100 * i));
      }
    });
    expect(within[NativePlayerControls] ?? 0, 0);

    final next = await rebuilds(() => report(tester, video, ms(101000)));
    expect(next[NativePlayerControls], 1);
    expect(find.text('01:41'), findsOneWidget);
  });

  testWidgets(
      'controls up: the overlay is built once a second, the scrubber on '
      'every report', (tester) async {
    final video = await pumpPlaying(tester, visible: true);
    await report(tester, video, ms(100000));
    expect(find.text('01:40'), findsOneWidget);

    PlayerScrubber scrubber() =>
        tester.widget<PlayerScrubber>(find.byType(PlayerScrubber));

    final within = await rebuilds(() async {
      for (var i = 1; i <= 9; i++) {
        final at = ms(100000 + 100 * i);
        await report(tester, video, at);
        expect(scrubber().position, at, reason: 'the thumb follows');
      }
    });
    expect(within[NativePlayerControls] ?? 0, 0);
    expect(within[PlayerScrubber], 9);
    expect(find.text('01:40'), findsOneWidget);

    await report(tester, video, ms(101000));
    expect(find.text('01:41'), findsOneWidget);
    expect(scrubber().position, ms(101000));
  });

  testWidgets('the buffered mark follows without a new second', (tester) async {
    final video = await pumpPlaying(tester, visible: true);
    await report(tester, video, ms(100000));
    PlayerScrubber scrubber() =>
        tester.widget<PlayerScrubber>(find.byType(PlayerScrubber));
    expect(scrubber().buffered, Duration.zero);

    final counts = await rebuilds(() async {
      video.value = video.value.copyWith(buffered: [
        DurationRange(Duration.zero, const Duration(seconds: 90)),
        DurationRange(
            const Duration(seconds: 95), const Duration(seconds: 130)),
      ]);
      await tester.pump();
    });
    expect(scrubber().buffered, const Duration(seconds: 130));
    expect(counts[NativePlayerControls] ?? 0, 0);
  });

  testWidgets('the scrubber seeks against the length the player reports now',
      (tester) async {
    final video = await pumpPlaying(tester, visible: true);
    await report(tester, video, ms(100000));
    // A tap at the very end: clamped off the end itself.
    final bar = tester.getRect(find.byType(PlayerScrubber));
    await tester.tapAt(Offset(bar.right - 1, bar.center.dy));
    await tester.pump();
    final asked = platform.seeks.last.$2;
    expect(asked, lessThan(const Duration(seconds: 1400)));
    expect(asked, greaterThan(const Duration(seconds: 1380)));
  });

  testWidgets('pause and play change the button at once', (tester) async {
    final video = await pumpPlaying(tester, visible: true);
    expect(find.byTooltip('Pause'), findsOneWidget);
    video.value = video.value.copyWith(isPlaying: false);
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget);
    video.value = video.value.copyWith(isPlaying: true);
    await tester.pump();
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('a caption shows and goes without a new second', (tester) async {
    final video = await pumpPlaying(tester, visible: false);
    await report(tester, video, ms(100000));
    video.value = video.value.copyWith(
      position: ms(100200),
      caption: Caption(
          number: 1, start: ms(100200), end: ms(100600), text: 'Yare yare'),
    );
    await tester.pump();
    expect(find.text('Yare yare'), findsOneWidget);
    video.value =
        video.value.copyWith(position: ms(100700), caption: Caption.none);
    await tester.pump();
    expect(find.text('Yare yare'), findsNothing);
  });

  testWidgets(
      'the countdown turns on whole seconds LEFT, which a length with a '
      'fraction puts inside a second of position', (tester) async {
    final video = await pumpPlaying(
      tester,
      visible: false,
      duration: ms(1400500),
      onNext: () {},
    );
    // 9.1 s left, then 8.9 s left: both are second 1391 of position.
    await report(tester, video, ms(1391400));
    expect(find.text('Next episode in 10'), findsOneWidget);
    await report(tester, video, ms(1391600));
    expect(find.text('Next episode in 9'), findsOneWidget);
  });
}
