import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

void main() {
  late FakeVideoPlatform platform;
  late GetStorage box;
  var n = 0;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() async {
    afterNextFrame = (action) => action();
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    final name = 'native_player_state_${n++}';
    await GetStorage.init(name);
    box = GetStorage(name);
    await box.erase();
  });

  group('prefs', () {
    test('round-trip fit, subtitle size and background', () {
      NativePlayerPrefs(
        fit: VideoFit.zoom,
        subtitleSize: SubtitleSize.large,
        subtitleBackground: true,
      ).save(box);
      final p = NativePlayerPrefs.load(box);
      expect(p.fit, VideoFit.zoom);
      expect(p.subtitleSize, SubtitleSize.large);
      expect(p.subtitleBackground, isTrue);
    });

    test('unknown or missing values load as defaults', () {
      box.write('nativePlayerFit', 'banana');
      final p = NativePlayerPrefs.load(box);
      expect(p.fit, VideoFit.fit);
      expect(p.subtitleSize, SubtitleSize.medium);
      expect(p.subtitleBackground, isFalse);
    });

    test('captions have no box by default', () async {
      expect(NativePlayerPrefs().subtitleBackground, isFalse);
      final c = await startNativePlayer(platform);
      expect(c.subtitleBackground.value, isFalse);
    });

    group('the box saved before it became opt-in', () {
      // Until 2026-12-03 the box was on by default and every save wrote
      // `nativePlayerSubtitleBg: true`, chosen or not.
      test('an old saved true loads as off', () {
        box.write('nativePlayerSubtitleBg', true);
        expect(NativePlayerPrefs.load(box).subtitleBackground, isFalse);
      });

      test('an old saved false stays off', () {
        box.write('nativePlayerSubtitleBg', false);
        expect(NativePlayerPrefs.load(box).subtitleBackground, isFalse);
      });

      test('is forgotten once only: a box turned on afterwards stays on', () {
        box.write('nativePlayerSubtitleBg', true);
        final p = NativePlayerPrefs.load(box);
        expect(p.subtitleBackground, isFalse);
        p.subtitleBackground = true;
        p.save(box);
        expect(NativePlayerPrefs.load(box).subtitleBackground, isTrue);
        // And again on the launch after that.
        NativePlayerPrefs.load(box).save(box);
        expect(NativePlayerPrefs.load(box).subtitleBackground, isTrue);
      });

      test('saving anything else does not bring the old box back', () {
        box.write('nativePlayerSubtitleBg', true);
        final p = NativePlayerPrefs.load(box)..speed = 1.5;
        p.save(box);
        expect(NativePlayerPrefs.load(box).subtitleBackground, isFalse);
        expect(box.hasData('nativePlayerSubtitleBg'), isFalse);
      });

      test('a value that is not a bool loads as off', () {
        box.write('nativePlayerSubtitleBox', 'yes');
        expect(NativePlayerPrefs.load(box).subtitleBackground, isFalse);
      });
    });

    test('enum labels and values', () {
      expect(VideoFit.values.map((f) => f.label), ['Fit', 'Fill', 'Zoom']);
      expect(VideoFit.values.map((f) => f.boxFit),
          [BoxFit.contain, BoxFit.fill, BoxFit.cover]);
      expect(SubtitleSize.values.map((s) => s.label),
          ['Small', 'Medium', 'Large']);
      expect(SubtitleSize.values.map((s) => s.fontSize), [14, 17, 21]);
    });
  });

  test('the caption background is saved when it is turned on, and off',
      () async {
    final prefs = NativePlayerPrefs.load(box);
    final told = <NativePlayerPrefs>[];
    // Saved the way the watch page saves them.
    final c =
        await startNativePlayer(platform, prefs: prefs, onPrefsChanged: (p) {
      told.add(p);
      p.save(box);
    });

    c.setSubtitleBackground(true);
    expect(c.subtitleBackground.value, isTrue);
    expect(prefs.subtitleBackground, isTrue);
    expect(told, [same(prefs)]);
    // What the next episode, and the next launch, start with.
    expect(NativePlayerPrefs.load(box).subtitleBackground, isTrue);

    c.setSubtitleBackground(false);
    expect(c.subtitleBackground.value, isFalse);
    expect(prefs.subtitleBackground, isFalse);
    expect(told, hasLength(2));
    expect(NativePlayerPrefs.load(box).subtitleBackground, isFalse);
  });

  test('cycleFit goes fit, fill, zoom, fit and saves each', () async {
    final seen = <VideoFit>[];
    final c = await startNativePlayer(platform,
        onPrefsChanged: (p) => seen.add(p.fit));
    expect(c.cycleFit(), VideoFit.fill);
    expect(c.cycleFit(), VideoFit.zoom);
    expect(c.cycleFit(), VideoFit.fit);
    expect(seen, [VideoFit.fill, VideoFit.zoom, VideoFit.fit]);
    expect(c.fit.value, VideoFit.fit);
  });

  group('2x hold', () {
    test('boost leaves speed and prefs alone and end restores it', () async {
      final prefs = NativePlayerPrefs(speed: 1.25);
      final c = await startNativePlayer(platform, prefs: prefs);
      await c.startBoost();
      expect(c.boosting.value, isTrue);
      expect(platform.speeds.last, 2.0);
      expect(c.speed.value, 1.25);
      expect(prefs.speed, 1.25);
      await c.endBoost();
      expect(c.boosting.value, isFalse);
      expect(platform.speeds.last, 1.25);
    });

    test('endBoost is a no-op when not boosting', () async {
      final c = await startNativePlayer(platform);
      final before = platform.speeds.length;
      await c.endBoost();
      expect(platform.speeds.length, before);
    });

    test('startBoost while paused does nothing', () async {
      final c = await startNativePlayer(platform);
      await c.pause();
      final before = platform.speeds.length;
      await c.startBoost();
      expect(c.boosting.value, isFalse);
      expect(platform.speeds.length, before);
    });

    test('a quality switch mid-boost ends it at the chosen speed', () async {
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(speed: 1.25));
      await Future<void>.delayed(Duration.zero);
      await c.startBoost();
      await c.selectQuality('720p');
      expect(c.boosting.value, isFalse);
      expect(platform.speeds.last, 1.25);
      expect(platform.created.length, 2);
    });

    test('a quality switch while 2x is being applied leaves no hold', () async {
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(speed: 1.25));
      await Future<void>.delayed(Duration.zero);
      final boost = c.startBoost();
      await c.selectQuality('720p');
      await boost;
      expect(c.boosting.value, isFalse);
      expect(platform.speeds.last, 1.25);
      expect(c.prefs.speed, 1.25);
    });
  });

  test('lock toggles and is not persisted', () async {
    var saves = 0;
    final c = await startNativePlayer(platform, onPrefsChanged: (_) => saves++);
    expect(c.locked.value, isFalse);
    c.toggleLock();
    expect(c.locked.value, isTrue);
    c.toggleLock();
    expect(c.locked.value, isFalse);
    expect(saves, 0);
  });

  testWidgets('the video is drawn with the chosen fit', (tester) async {
    final c = (await tester.runAsync(() => startNativePlayer(platform,
        prefs: NativePlayerPrefs(fit: VideoFit.zoom))))!;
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
        controlsVisible: false.obs,
        onToggleControls: () {},
        onInteract: () {},
      )),
    ));
    await tester.pump();

    BoxFit fitOf() => tester.widget<FittedBox>(find.byType(FittedBox)).fit;
    expect(fitOf(), BoxFit.cover);
    expect(
        find.ancestor(
            of: find.byType(FittedBox), matching: find.byType(ClipRect)),
        findsWidgets);

    c.setFit(VideoFit.fit);
    await tester.pump();
    expect(fitOf(), BoxFit.contain);
  });
}
