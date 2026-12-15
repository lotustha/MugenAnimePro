import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_scrubber.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/watch_player.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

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

  Future<NativePlaybackController> start(WidgetTester tester,
          {SkipRange? intro, SkipRange? outro}) async =>
      (await tester.runAsync(
          () => startNativePlayer(platform, intro: intro, outro: outro)))!;

  NativePlayerHostUi ui({VoidCallback? onNext, bool fullscreen = false}) =>
      NativePlayerHostUi(
        title: 'Cyborg 009',
        episodeLine: 'E1 · Nora Inu "G"',
        onBack: () {},
        fullscreen: fullscreen,
        onToggleFullscreen: () {},
        onNextEpisode: onNext,
      );

  Future<void> pumpView(
    WidgetTester tester,
    NativePlaybackController c,
    NativePlayerHostUi hostUi, {
    bool visible = true,
    Size size = const Size(360, 202),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: NativePlayerView(
          player: c,
          hostUi: hostUi,
          controlsVisible: visible.obs,
          onToggleControls: () {},
          onInteract: () {},
        ),
      ),
    ));
    await tester.pump();
  }

  Future<void> seek(
      WidgetTester tester, NativePlaybackController c, int s) async {
    await tester.runAsync(() => c.seekTo(s));
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('Next ep button', () {
    testWidgets('shown with onNextEpisode; tap calls it', (tester) async {
      var nexts = 0;
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () => nexts++),
          size: const Size(800, 450));
      expect(find.text('Next ep'), findsOneWidget);
      expect(find.byTooltip('Next episode'), findsOneWidget);
      await tester.tap(find.text('Next ep'));
      await tester.pump();
      expect(nexts, 1);
    });

    testWidgets('absent without onNextEpisode', (tester) async {
      final c = await start(tester);
      await pumpView(tester, c, ui(), size: const Size(800, 450));
      expect(find.text('Next ep'), findsNothing);
      expect(find.byTooltip('Next episode'), findsNothing);
    });

    // Row 2 in the test font: 241 dp of fixed buttons, so 377 wide leaves
    // the label 136 dp -- inside the chip's 2 dp of border.
    testWidgets('label at the edge of fitting: no overflow', (tester) async {
      final c = await start(tester);
      for (final w in [375.0, 376.0, 377.0, 378.0, 379.0]) {
        await pumpView(tester, c, ui(onNext: () {}), size: Size(w, 212));
        expect(tester.takeException(), isNull, reason: 'width $w');
        expect(find.byTooltip('Next episode'), findsOneWidget);
      }
    });

    testWidgets('narrow: still reachable, nothing overflows', (tester) async {
      var nexts = 0;
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () => nexts++));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Next episode'));
      await tester.pump();
      expect(nexts, 1);
    });
  });

  group('countdown', () {
    testWidgets('1392 s of 1400: Next episode in 8, tap calls onNextEpisode',
        (tester) async {
      var nexts = 0;
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () => nexts++), visible: false);
      await seek(tester, c, 1392);
      expect(find.text('Next episode in 8'), findsOneWidget);
      await tester.tap(find.text('Next episode in 8'));
      await tester.pump();
      expect(nexts, 1);
    });

    testWidgets('fullscreen with the controls up it sits above the bars',
        (tester) async {
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () {}, fullscreen: true),
          size: const Size(800, 360));
      await seek(tester, c, 1392);
      final pill = tester.getRect(find.text('Next episode in 8'));
      final bar = tester.getRect(find.byType(PlayerScrubber));
      expect(pill.bottom, lessThanOrEqualTo(bar.top));
      final fwd = tester.getRect(find.byTooltip('Forward 10 seconds'));
      expect(pill.overlaps(fwd), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('windowed with the controls up it gives way to Next ep',
        (tester) async {
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () {}));
      await seek(tester, c, 1392);
      expect(find.textContaining('Next episode in'), findsNothing);
      expect(find.byTooltip('Next episode').hitTestable(), findsOneWidget);
    });

    testWidgets('1380 s: no pill', (tester) async {
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () {}), visible: false);
      await seek(tester, c, 1380);
      expect(find.textContaining('Next episode in'), findsNothing);
    });

    testWidgets('no onNextEpisode at 1395 s: no pill', (tester) async {
      final c = await start(tester);
      await pumpView(tester, c, ui(), visible: false);
      await seek(tester, c, 1395);
      expect(find.textContaining('Next episode in'), findsNothing);
    });

    testWidgets('paused: no pill', (tester) async {
      final c = await start(tester);
      await pumpView(tester, c, ui(onNext: () {}), visible: false);
      await seek(tester, c, 1392);
      c.togglePlay();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Next episode in'), findsNothing);
    });
  });

  // Skip pill against the bottom row and the transport on the windowed
  // player, now that Next ep shares row 2.
  for (final size in const [Size(360, 202), Size(412, 232)]) {
    for (final visible in [true, false]) {
      testWidgets(
          'Skip intro clears transport and row 2 at '
          '${size.width.toInt()}x${size.height.toInt()} '
          '(controls ${visible ? 'shown' : 'hidden'})', (tester) async {
        final c = await start(tester, intro: const SkipRange(90, 176));
        await pumpView(tester, c, ui(onNext: () {}),
            visible: visible, size: size);
        await seek(tester, c, 100);
        expect(tester.takeException(), isNull);

        final pillFinder = find.ancestor(
            of: find.text('Skip intro'), matching: find.byType(Material));
        final pill = tester.getRect(pillFinder.first);
        // Natural size: never scaled down to fit.
        expect(
            find.ancestor(
                of: find.text('Skip intro'), matching: find.byType(FittedBox)),
            findsNothing);
        expect(pill.height, greaterThanOrEqualTo(32));

        // Forward 10 is checked shown or hidden (it is where the pill used
        // to collide); the rest only while they can be touched.
        final fwd = tester.getRect(find.byTooltip('Forward 10 seconds'));
        expect(pill.overlaps(fwd), isFalse, reason: '$pill vs fwd $fwd');
        for (final tip in [
          'Back 10 seconds',
          'Pause',
          'Lock controls',
          'Speed',
          'Aspect',
          'Next episode',
          'Fullscreen',
        ]) {
          final f = find.byTooltip(tip).hitTestable();
          if (!visible) {
            expect(f, findsNothing, reason: tip);
            continue;
          }
          expect(f, findsOneWidget, reason: tip);
          final r = tester.getRect(f);
          expect(pill.overlaps(r), isFalse, reason: '$tip: $pill vs $r');
        }
      });
    }
  }

  // The countdown and Skip outro at once (an outro running into the last
  // ten seconds).
  final transportTips = ['Back 10 seconds', 'Pause', 'Forward 10 seconds'];

  void expectClearOfTransport(WidgetTester tester, List<Rect> pills) {
    for (final tip in transportTips) {
      final r = tester.getRect(find.byTooltip(tip));
      for (final p in pills) {
        expect(p.overlaps(r), isFalse, reason: '$tip $r vs pill $p');
      }
    }
  }

  Rect pillRect(WidgetTester tester, Finder text) => tester
      .getRect(find.ancestor(of: text, matching: find.byType(Material)).first);

  // Band = height - 132 (bars). 290: just over the one-pill threshold (152),
  // too short for both; 364: room for both stacked.
  for (final h in [290.0, 364.0]) {
    testWidgets(
        'fullscreen ${h.toInt()} high, controls up: countdown and Skip outro '
        'clear the transport', (tester) async {
      final c = await start(tester, outro: const SkipRange(1380, 1399));
      await pumpView(tester, c, ui(onNext: () {}, fullscreen: true),
          size: Size(h * 16 / 9, h));
      await seek(tester, c, 1392);
      expect(tester.takeException(), isNull);
      final pills = [pillRect(tester, find.text('Skip outro'))];
      final countdown = find.text('Next episode in 8');
      if (h >= 364) {
        expect(countdown, findsOneWidget);
      }
      if (countdown.evaluate().isNotEmpty) {
        pills.add(pillRect(tester, countdown));
      } else {
        // Next ep stands in for it.
        expect(find.byTooltip('Next episode').hitTestable(), findsOneWidget);
      }
      expectClearOfTransport(tester, pills);
      final scrubber = tester.getRect(find.byType(PlayerScrubber));
      for (final p in pills) {
        expect(p.bottom, lessThanOrEqualTo(scrubber.top));
      }
    });
  }

  for (final size in const [Size(360, 202), Size(412, 232)]) {
    testWidgets(
        'windowed ${size.width.toInt()}x${size.height.toInt()}, controls '
        'hidden: countdown and Skip outro together', (tester) async {
      final c = await start(tester, outro: const SkipRange(1380, 1399));
      await pumpView(tester, c, ui(onNext: () {}), visible: false, size: size);
      await seek(tester, c, 1392);
      expect(tester.takeException(), isNull);
      final skip = pillRect(tester, find.text('Skip outro'));
      final countdown = pillRect(tester, find.text('Next episode in 8'));
      expect(skip.overlaps(countdown), isFalse);
      expectClearOfTransport(tester, [skip, countdown]);
      expect(countdown.top, greaterThanOrEqualTo(0));
    });
  }

  testWidgets('text scale 1.3: the inline Skip pill keeps its whole label',
      (tester) async {
    final c = await start(tester, intro: const SkipRange(90, 176));
    await pumpView(tester, c, ui(onNext: () {}), textScale: 1.3);
    await seek(tester, c, 100);
    expect(tester.takeException(), isNull);
    final label = tester.getRect(find.text('Skip intro'));
    final pill = pillRect(tester, find.text('Skip intro'));
    final screen = Offset.zero & const Size(360, 202);
    expect(pill.contains(label.topLeft) && pill.contains(label.bottomRight),
        isTrue,
        reason: '$label in $pill');
    expect(screen.contains(pill.topLeft) && screen.contains(pill.bottomRight),
        isTrue,
        reason: '$pill on screen');
    expectClearOfTransport(tester, [pill]);
    for (final tip in ['Lock controls', 'Next episode', 'Fullscreen']) {
      final r = tester.getRect(find.byTooltip(tip));
      expect(pill.overlaps(r), isFalse, reason: '$tip $r vs $pill');
    }
  });

  group('UpNextCard', () {
    Future<void> pumpCard(WidgetTester tester, UpNext next,
        {VoidCallback? onPlay, VoidCallback? onDismiss}) async {
      await tester.binding.setSurfaceSize(const Size(360, 202));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: UpNextCard(
            next: next,
            onPlay: onPlay ?? () {},
            onDismiss: onDismiss ?? () {},
          ),
        ),
      ));
    }

    testWidgets('episode: label, Play and Not now', (tester) async {
      var plays = 0, dismisses = 0;
      await pumpCard(
          tester, UpNext.inThisSeason(Episode(order: 2, title: 'Kanojo')),
          onPlay: () => plays++, onDismiss: () => dismisses++);
      expect(tester.takeException(), isNull);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text('Episode 2 · Kanojo'), findsOneWidget);
      expect(find.text('Starts from the first episode'), findsNothing);

      final play = tester.widget<ButtonStyleButton>(find.ancestor(
          of: find.text('Play'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      // The off-white action with dark text on it, not the accent.
      expect(play.style!.backgroundColor!.resolve(<WidgetState>{}),
          AppColors.action);
      expect(play.style!.foregroundColor!.resolve(<WidgetState>{}),
          AppColors.onAction);
      expect(tester.widget<Text>(find.text('Episode 2 · Kanojo')).style!.color,
          AppColors.text);

      await tester.tap(find.text('Play'));
      await tester.pump();
      expect(plays, 1);
      expect(dismisses, 0);
      await tester.tap(find.text('Not now'));
      await tester.pump();
      expect(dismisses, 1);
      expect(plays, 1);
    });

    testWidgets('season jump says it starts from the first episode',
        (tester) async {
      await pumpCard(
          tester, UpNext.nextSeason(Season(title: 'Season 2', season: '2')));
      expect(tester.takeException(), isNull);
      expect(find.text('Season 2'), findsOneWidget);
      expect(find.text('Starts from the first episode'), findsOneWidget);
    });
  });
}
