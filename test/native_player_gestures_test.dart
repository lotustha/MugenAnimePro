import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_gestures.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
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

  group('SeekTapAccumulator', () {
    Duration ms(int v) => Duration(milliseconds: v);

    test('right taps build a streak', () {
      final a = SeekTapAccumulator();
      expect(a.tap(TapSide.right, ms(0)), isA<PendingToggle>());
      expect((a.tap(TapSide.right, ms(200)) as SeekStreak).totalSeconds, 10);
      expect((a.tap(TapSide.right, ms(600)) as SeekStreak).totalSeconds, 20);
      expect((a.tap(TapSide.right, ms(1100)) as SeekStreak).totalSeconds, 30);
    });

    test('taps too far apart are two toggles', () {
      final a = SeekTapAccumulator();
      expect(a.tap(TapSide.right, ms(0)), isA<PendingToggle>());
      expect(a.tap(TapSide.right, ms(350)), isA<PendingToggle>());
    });

    test('taps on different sides are toggles', () {
      final a = SeekTapAccumulator();
      expect(a.tap(TapSide.right, ms(0)), isA<PendingToggle>());
      expect(a.tap(TapSide.left, ms(200)), isA<PendingToggle>());
    });

    test('left is negative', () {
      final a = SeekTapAccumulator();
      expect(a.tap(TapSide.left, ms(0)), isA<PendingToggle>());
      expect((a.tap(TapSide.left, ms(200)) as SeekStreak).totalSeconds, -10);
    });

    test('a streak ends after the streak window', () {
      final a = SeekTapAccumulator();
      a.tap(TapSide.right, ms(0));
      expect(a.tap(TapSide.right, ms(200)), isA<SeekStreak>());
      expect(a.tap(TapSide.right, ms(1000)), isA<PendingToggle>());
    });
  });

  group('NativePlayerGestures', () {
    const size = Size(400, 225);
    late int toggles;
    late int interacts;
    late Duration Function() clock;

    setUp(() {
      toggles = 0;
      interacts = 0;
    });

    Future<NativePlaybackController> start(WidgetTester tester,
        {int at = 100}) async {
      final epoch = tester.binding.clock.now();
      clock = () => tester.binding.clock.now().difference(epoch);
      final c = (await tester.runAsync(() => startNativePlayer(platform)))!;
      await tester.runAsync(() => c.seekTo(at));
      return c;
    }

    Widget gestures(NativePlaybackController c, {bool fullscreen = false}) =>
        SizedBox.fromSize(
          size: size,
          child: NativePlayerGestures(
            player: c,
            fullscreen: fullscreen,
            onToggle: () => toggles++,
            onInteract: () => interacts++,
            clock: clock,
          ),
        );

    Future<void> pump(WidgetTester tester, NativePlaybackController c,
        {bool fullscreen = false}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: gestures(c, fullscreen: fullscreen),
          ),
        ),
      ));
      await tester.pump();
    }

    const left = Offset(100, 112);
    const right = Offset(300, 112);
    Duration lastSeek() => platform.seeks.last.$2;

    Future<void> doubleTap(WidgetTester tester, Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at);
      await tester.pump();
    }

    testWidgets('single tap toggles after 300 ms', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 299));
      expect(toggles, 0);
      await tester.pump(const Duration(milliseconds: 2));
      expect(toggles, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(toggles, 1);
    });

    testWidgets('double tap right seeks +10, more taps add up', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      await doubleTap(tester, right);
      expect(lastSeek(), const Duration(seconds: 110));
      expect(find.text('+10s'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(right);
      await tester.pump();
      expect(lastSeek(), const Duration(seconds: 130));
      expect(find.text('+30s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 300));
      expect(toggles, 0);
      expect(find.text('+30s'), findsNothing);
    });

    testWidgets('double tap near the end stops a second short', (tester) async {
      final c = await start(tester, at: 1395);
      await pump(tester, c);
      await doubleTap(tester, right);
      expect(lastSeek(), const Duration(seconds: 1399));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('double tap left near the start stops at 0', (tester) async {
      final c = await start(tester, at: 5);
      await pump(tester, c);
      await doubleTap(tester, left);
      expect(lastSeek(), Duration.zero);
      expect(find.text('-10s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    for (final cancel in [false, true]) {
      testWidgets('long press holds 2x until ${cancel ? 'cancel' : 'release'}',
          (tester) async {
        final c = await start(tester);
        await pump(tester, c);
        final g = await tester.startGesture(right);
        await tester.pump(const Duration(milliseconds: 600));
        expect(platform.speeds.last, 2.0);
        expect(find.text('2× speed'), findsOneWidget);
        if (cancel) {
          await g.cancel();
        } else {
          await g.up();
        }
        await tester.pump();
        expect(platform.speeds.last, 1.0);
        expect(c.boosting.value, isFalse);
        expect(c.prefs.speed, 1.0);
        expect(c.speed.value, 1.0);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('2× speed'), findsNothing);
        expect(toggles, 0);
      });
    }

    testWidgets('unmounting mid-hold ends the 2x', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      final g = await tester.startGesture(right);
      await tester.pump(const Duration(milliseconds: 600));
      expect(c.boosting.value, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(c.boosting.value, isFalse);
      expect(platform.speeds.last, 1.0);
      await g.up();
    });

    testWidgets('horizontal drag previews and seeks once', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      final before = platform.seeks.length;
      final g = await tester.startGesture(left);
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(find.text('+0:18 / 01:58'), findsOneWidget);
      expect(platform.seeks.length, before);
      await g.up();
      await tester.pump();
      expect(platform.seeks.length, before + 1);
      expect(lastSeek(), const Duration(seconds: 118));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('+0:18 / 01:58'), findsNothing);
      expect(toggles, 0);
    });

    // Some Android 10/11 phones report a touch position that is not a number.
    testWidgets('a non-finite touch position is ignored mid-seek',
        (tester) async {
      final c = await start(tester);
      await pump(tester, c, fullscreen: true);

      final g = await tester.startGesture(left);
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      await g.moveTo(const Offset(double.nan, double.nan));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(c.playheadSeconds, greaterThan(100));
    });

    testWidgets('dragging past the end stops a second short', (tester) async {
      final c = await start(tester, at: 1380);
      await pump(tester, c);
      await tester.dragFrom(left, const Offset(200, 0));
      await tester.pump();
      expect(lastSeek(), const Duration(seconds: 1399));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('windowed vertical drag scrolls the page', (tester) async {
      final c = await start(tester);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: scroll,
            children: [
              Align(alignment: Alignment.topLeft, child: gestures(c)),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ));
      await tester.pump();
      await tester.dragFrom(right, const Offset(0, -200));
      await tester.pump();
      expect(scroll.offset, greaterThan(0));
      await tester.pump(const Duration(seconds: 1));
    });

    Future<void> pinch(WidgetTester tester, double from, double to) async {
      const centre = Offset(200, 112);
      final a = await tester.startGesture(centre - Offset(from, 0));
      final b = await tester.startGesture(centre + Offset(from, 0), pointer: 7);
      const steps = 5;
      final step = (to - from) / steps;
      for (var i = 0; i < steps; i++) {
        await a.moveBy(Offset(-step, 0));
        await b.moveBy(Offset(step, 0));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pump();
    }

    testWidgets('fullscreen pinch out zooms, pinch in fits', (tester) async {
      final c = await start(tester);
      await pump(tester, c, fullscreen: true);
      await pinch(tester, 50, 100);
      expect(c.fit.value, VideoFit.zoom);
      expect(find.text('Zoom'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await pinch(tester, 100, 40);
      expect(c.fit.value, VideoFit.fit);
      expect(find.text('Fit'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('windowed pinch leaves the fit alone', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      await pinch(tester, 50, 100);
      expect(c.fit.value, VideoFit.fit);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('fullscreen one-finger horizontal drag seeks', (tester) async {
      final c = await start(tester);
      await pump(tester, c, fullscreen: true);
      final before = platform.seeks.length;
      await tester.dragFrom(left, const Offset(80, 0));
      await tester.pump();
      expect(platform.seeks.length, before + 1);
      expect(lastSeek(), const Duration(seconds: 118));
      await tester.pump(const Duration(seconds: 1));
    });

    for (final fullscreen in [false, true]) {
      testWidgets(
          'locked (${fullscreen ? 'fullscreen' : 'windowed'}): '
          'no seek, no speed, no fit', (tester) async {
        final c = await start(tester);
        c.toggleLock();
        await pump(tester, c, fullscreen: fullscreen);
        final seeks = platform.seeks.length;
        final speeds = platform.speeds.length;

        await doubleTap(tester, right);
        await tester.pump(const Duration(seconds: 1));
        final g = await tester.startGesture(right);
        await tester.pump(const Duration(milliseconds: 600));
        await g.up();
        await tester.pump();
        await tester.dragFrom(left, const Offset(120, 0));
        await tester.pump();
        await pinch(tester, 50, 100);
        await tester.pump(const Duration(seconds: 1));

        expect(platform.seeks.length, seeks);
        expect(platform.speeds.length, speeds);
        expect(c.boosting.value, isFalse);
        expect(c.fit.value, VideoFit.fit);
        expect(find.text('2× speed'), findsNothing);
      });
    }

    testWidgets('locked: a tap reveals the unlock button, never hides it',
        (tester) async {
      final c = await start(tester);
      c.toggleLock();
      await pump(tester, c);
      await tester.tapAt(right);
      await tester.pump();
      expect(interacts, 1);
      expect(toggles, 0);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(right);
      await tester.pump(const Duration(seconds: 1));
      expect(interacts, 2);
      expect(toggles, 0);
    });

    testWidgets('double tap is timed from the press, not the lift',
        (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      final seeks = platform.seeks.length;
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 250));
      final g = await tester.startGesture(right);
      await tester.pump(const Duration(milliseconds: 90));
      await g.up();
      await tester.pump();
      expect(platform.seeks.length, seeks + 1);
      expect(lastSeek(), const Duration(seconds: 110));
      await tester.pump(const Duration(seconds: 2));
      expect(toggles, 0);
    });

    testWidgets('gestures never summon hidden controls', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      await doubleTap(tester, right);
      await tester.pump(const Duration(seconds: 2));
      await tester.dragFrom(left, const Offset(80, 0));
      await tester.pump(const Duration(seconds: 1));
      final g = await tester.startGesture(right);
      await tester.pump(const Duration(milliseconds: 600));
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      expect(interacts, 0);
    });

    testWidgets('going fullscreen mid-drag drops the preview, no seek',
        (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      final seeks = platform.seeks.length;
      final g = await tester.startGesture(left);
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(find.text('+0:18 / 01:58'), findsOneWidget);
      await pump(tester, c, fullscreen: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('+0:18 / 01:58'), findsNothing);
      await g.moveBy(const Offset(40, 0));
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(platform.seeks.length, seeks);
      expect(find.textContaining(' / '), findsNothing);
    });

    testWidgets('locking mid-drag drops the preview, no seek', (tester) async {
      final c = await start(tester);
      await pump(tester, c);
      final seeks = platform.seeks.length;
      final g = await tester.startGesture(left);
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(find.text('+0:18 / 01:58'), findsOneWidget);
      c.toggleLock();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('+0:18 / 01:58'), findsNothing);
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(platform.seeks.length, seeks);
    });
  });

  group('under the real controls', () {
    const size = Size(400, 225);

    Future<(NativePlaybackController, RxBool)> view(WidgetTester tester,
        {required bool visible}) async {
      final epoch = tester.binding.clock.now();
      final c = (await tester.runAsync(() => startNativePlayer(platform)))!;
      await tester.runAsync(() => c.seekTo(100));
      final chrome = visible.obs;
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NativePlayerView(
            player: c,
            hostUi: NativePlayerHostUi(
              title: 'Cyborg 009',
              onBack: () {},
              fullscreen: false,
              onToggleFullscreen: () {},
            ),
            controlsVisible: chrome,
            onToggleControls: () => chrome.toggle(),
            // The watch page's revealChrome.
            onInteract: () => chrome.value = true,
            gestureClock: () => tester.binding.clock.now().difference(epoch),
          ),
        ),
      ));
      await tester.pump();
      return (c, chrome);
    }

    testWidgets('hidden chrome: three taps in the bottom band seek +30',
        (tester) async {
      final (_, chrome) = await view(tester, visible: false);
      final from = platform.seeks.length;
      const at = Offset(300, 157);
      for (var i = 0; i < 4; i++) {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(platform.seeks.skip(from).map((s) => s.$2.inSeconds).toList(),
          [110, 120, 130]);
      expect(chrome.value, isFalse);
      expect(find.text('+30s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('shown chrome steps aside for a streak and a drag',
        (tester) async {
      final (_, chrome) = await view(tester, visible: true);
      final from = platform.seeks.length;
      const at = Offset(300, 205);
      for (var i = 0; i < 4; i++) {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(platform.seeks.skip(from).map((s) => s.$2.inSeconds).toList(),
          [110, 120, 130]);
      await tester.pump(const Duration(seconds: 2));
      expect(chrome.value, isTrue);
      expect(
          find.byTooltip('Forward 10 seconds').hitTestable(), findsOneWidget);

      final g = await tester.startGesture(const Offset(40, 112));
      await g.moveBy(const Offset(40, 0));
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(find.text('+0:18 / 02:28'), findsOneWidget);
      // The overlay is out of the way while dragging.
      expect(find.byTooltip('Forward 10 seconds').hitTestable(), findsNothing);
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.byTooltip('Forward 10 seconds').hitTestable(), findsOneWidget);
    });
  });
}
