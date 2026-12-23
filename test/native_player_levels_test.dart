import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/device_levels.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_gestures.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

class FakeLevels implements DeviceLevels {
  Future<void>? brightnessGate;
  double b = 0.5;
  double v = 0.4;
  final brightnessSets = <double>[];
  final volumeSets = <double>[];
  int resets = 0;

  @override
  Future<double> brightness() async {
    await brightnessGate;
    return b;
  }

  @override
  Future<void> setBrightness(double x) async => brightnessSets.add(x);
  @override
  Future<void> resetBrightness() async => resets++;
  @override
  Future<double> volume() async => v;
  @override
  Future<void> setVolume(double x) async => volumeSets.add(x);
}

void main() {
  late FakeVideoPlatform platform;
  late FakeLevels levels;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('lv_test').path;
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
    levels = FakeLevels();
  });

  const size = Size(800, 360);
  const leftStart = Offset(200, 5);
  const rightStart = Offset(600, 5);

  Future<NativePlaybackController> start(WidgetTester tester) async =>
      (await tester.runAsync(() => startNativePlayer(platform)))!;

  Widget host(NativePlaybackController c, {required bool fullscreen}) =>
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: size,
              child: NativePlayerGestures(
                player: c,
                fullscreen: fullscreen,
                onToggle: () {},
                onInteract: () {},
                levels: levels,
              ),
            ),
          ),
        ),
      );

  Future<void> pump(WidgetTester tester, NativePlaybackController c,
      {bool fullscreen = true}) async {
    await tester.pumpWidget(host(c, fullscreen: fullscreen));
    await tester.pump();
  }

  Future<void> swipe(WidgetTester tester, Offset from, double dy) async {
    final g = await tester.startGesture(from);
    await g.moveBy(Offset(0, dy / 2));
    await tester.pump();
    await g.moveBy(Offset(0, dy / 2));
    await tester.pump();
    await g.up();
    await tester.pump();
  }

  testWidgets('left half swipe up raises brightness, indicator fades',
      (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, leftStart, -180);
    expect(levels.brightnessSets.last, closeTo(1.0, 0.03));
    expect(levels.volumeSets, isEmpty);
    expect(find.text('100%'), findsOneWidget);
    expect(find.byIcon(Icons.brightness_6_rounded), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('100%'), findsNothing);
  });

  testWidgets('right half swipe down to the bottom mutes', (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, rightStart, 340);
    expect(levels.volumeSets.last, 0.0);
    expect(levels.brightnessSets, isEmpty);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('volume swipe up shows the volume icon', (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, rightStart, -72);
    expect(levels.volumeSets.last, closeTo(0.6, 0.03));
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('brightness never drops under the floor', (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, leftStart, 340);
    expect(levels.brightnessSets.last, 0.05);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('windowed: vertical swipes change nothing', (tester) async {
    final c = await start(tester);
    await pump(tester, c, fullscreen: false);
    await swipe(tester, leftStart, -180);
    await swipe(tester, rightStart, 180);
    expect(levels.brightnessSets, isEmpty);
    expect(levels.volumeSets, isEmpty);
    expect(levels.resets, 0);
  });

  testWidgets('locked: vertical swipes change nothing', (tester) async {
    final c = await start(tester);
    c.toggleLock();
    await pump(tester, c);
    await swipe(tester, leftStart, -180);
    await swipe(tester, rightStart, 180);
    expect(levels.brightnessSets, isEmpty);
    expect(levels.volumeSets, isEmpty);
  });

  testWidgets('leaving fullscreen restores brightness once', (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, leftStart, -100);
    expect(levels.resets, 0);
    await tester.pump(const Duration(seconds: 1));
    await pump(tester, c, fullscreen: false);
    expect(levels.resets, 1);
    await tester.pumpWidget(const SizedBox());
    expect(levels.resets, 1);
  });

  testWidgets('unmounting while fullscreen restores brightness once',
      (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, leftStart, -100);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    expect(levels.resets, 1);
  });

  testWidgets('a volume swipe alone restores nothing', (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await swipe(tester, rightStart, -100);
    await tester.pump(const Duration(seconds: 1));
    await pump(tester, c, fullscreen: false);
    await tester.pumpWidget(const SizedBox());
    expect(levels.resets, 0);
  });

  testWidgets('no swipe: brightness is never reset', (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    await pump(tester, c, fullscreen: false);
    await tester.pumpWidget(const SizedBox());
    expect(levels.resets, 0);
  });

  testWidgets('a second finger mid-swipe still fades the indicator',
      (tester) async {
    final c = await start(tester);
    await pump(tester, c);
    final g = await tester.startGesture(leftStart);
    await g.moveBy(const Offset(0, -60));
    await tester.pump();
    await g.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(find.text('78%'), findsOneWidget);
    final g2 = await tester.startGesture(const Offset(600, 200), pointer: 7);
    await tester.pump();
    await g2.moveBy(const Offset(10, 0));
    await tester.pump();
    await g2.up();
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.brightness_6_rounded), findsNothing);
  });

  testWidgets('lifting before the level is read still fades the indicator',
      (tester) async {
    final c = await start(tester);
    final gate = Completer<void>();
    levels.brightnessGate = gate.future;
    await pump(tester, c);
    await swipe(tester, leftStart, -100);
    expect(find.byIcon(Icons.brightness_6_rounded), findsNothing);
    gate.complete();
    await tester.pump();
    await tester.pump();
    expect(levels.brightnessSets, isNotEmpty);
    expect(find.byIcon(Icons.brightness_6_rounded), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.brightness_6_rounded), findsNothing);
  });

  testWidgets('a quality switch in fullscreen keeps the swiped brightness',
      (tester) async {
    final c = await start(tester);
    Widget keyed(String k, {bool fullscreen = true}) => MaterialApp(
          home: Scaffold(
            body: SizedBox.fromSize(
              size: size,
              child: NativePlayerGestures(
                key: ValueKey(k),
                player: c,
                fullscreen: fullscreen,
                onToggle: () {},
                onInteract: () {},
                levels: levels,
              ),
            ),
          ),
        );
    await tester.pumpWidget(keyed('a'));
    await tester.pump();
    await swipe(tester, leftStart, -100);
    await tester.pump(const Duration(seconds: 1));
    final level = levels.brightnessSets.last;
    levels.brightnessSets.clear();
    await tester.pumpWidget(keyed('b'));
    await tester.pump();
    expect(levels.resets, 1);
    expect(levels.brightnessSets.last, level);
    // Leaving fullscreen finally hands it back, once more.
    await tester.pumpWidget(keyed('b', fullscreen: false));
    expect(levels.resets, 2);
    await tester.pumpWidget(keyed('c'));
    await tester.pump();
    expect(levels.brightnessSets.last, level);
  });

  test('plugin failure path reads 0.5 and never throws', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const real = PluginDeviceLevels();
    expect(await real.brightness(), 0.5);
    expect(await real.volume(), 0.5);
    await real.setBrightness(0.7);
    await real.resetBrightness();
    await real.setVolume(0.3);
  });
}
