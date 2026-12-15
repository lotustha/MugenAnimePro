import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// Owner rule 2026-12-15: every video starts on Auto -- new episode, server
/// switch, player switch, resume -- unless the viewer picked a quality in
/// the episode on screen, which is then kept for that episode only. The
/// picker lists Auto first, with the height it plays at: `Auto (720p)`.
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

  group('stored', () {
    late GetStorage box;
    var n = 0;

    setUp(() async {
      final name = 'native_quality_start_${n++}';
      await GetStorage.init(name);
      box = GetStorage(name);
      await box.erase();
    });

    test('a fixed quality saved by an older version is not started on',
        () async {
      await box.write('nativePlayerQuality', '720p');
      final prefs = NativePlayerPrefs.load(box);
      expect(prefs.quality, kQualityAuto);

      final c = await startNativePlayer(platform, prefs: prefs);
      expect(c.quality.value, kQualityAuto);
      expect(platform.created.single.uri,
          'https://cdn.example/stream/master.m3u8');
    });

    test('a pick is never written for later episodes, and the old key goes',
        () async {
      await box.write('nativePlayerQuality', '480p');
      final prefs = NativePlayerPrefs.load(box);
      final c = await startNativePlayer(platform,
          prefs: prefs, onPrefsChanged: (p) => p.save(box));
      await Future<void>.delayed(Duration.zero);
      await c.selectQuality('720p');

      expect(box.hasData('nativePlayerQuality'), isFalse);
      expect(NativePlayerPrefs.load(box).quality, kQualityAuto);
    });
  });

  test("this episode's pick, handed to the next player, is started on",
      () async {
    // What the watch page does on a server switch, a player switch or a
    // resume within the episode: the pick it was told of comes back in.
    final c = await startNativePlayer(platform,
        prefs: NativePlayerPrefs(quality: '720p'));
    expect(c.quality.value, '720p');
    expect(platform.created.single.uri,
        'https://cdn.example/stream/720/index.m3u8');
  });

  test('Auto shows the height it plays at, snapped to a listed quality',
      () async {
    final c = await startNativePlayer(platform);
    await Future<void>.delayed(Duration.zero);
    // The fake stream draws 1920x1080.
    expect(c.playingQualityLabel, '1080p');
    expect(qualityDisplay(c.quality.value, c.playingQualityLabel),
        'Auto (1080p)');
    expect(c.qualities.first, kQualityAuto);
  });

  group('qualityLabelForHeight', () {
    const labels = ['Auto', '1080p', '720p', '480p'];
    test('the listed quality within 10 %', () {
      expect(qualityLabelForHeight(720, labels), '720p');
      expect(qualityLabelForHeight(704, labels), '720p');
      expect(qualityLabelForHeight(1072, labels), '1080p');
    });
    test('else its own height; nothing for none', () {
      expect(qualityLabelForHeight(360, labels), '360p');
      expect(qualityLabelForHeight(0, labels), isNull);
    });
    test('a fixed quality is shown as it is', () {
      expect(qualityDisplay('720p', '480p'), '720p');
      expect(qualityDisplay('Auto', null), 'Auto');
    });
  });
}
