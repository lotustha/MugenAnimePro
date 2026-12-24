import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

// Server 1's own subtitles in the built-in player: there to be picked, off
// over a dub, on under Japanese audio.

const _embed = 'https://ravok.buzz/video/0123456789abcdef0123456789abcdef';
const _hindi = VideoAudioTrack(id: '1', label: 'Hindi', language: 'hin', isSelected: true);
const _japanese = VideoAudioTrack(id: '2', label: 'Japanese', language: 'jpn', isSelected: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeVideoPlatform platform;
  final open = <NativePlaybackController>[];

  setUp(() {
    platform = FakeVideoPlatform()
      ..autoInitDuration = const Duration(minutes: 24)
      ..audioSupported = true
      ..audioTracks = const [_hindi, _japanese];
    VideoPlayerPlatform.instance = platform;
    afterNextFrame = (action) => action();
    resetSessionAudioPick();
  });
  tearDown(() {
    for (final c in open) {
      c.dispose();
    }
    open.clear();
    resetSessionAudioPick();
  });

  Future<NativePlaybackController> play(NativePlayerPrefs prefs) async {
    final link = await fireplayerPlan('https://cdn/s.m3u8', _embed,
        page: Future.value(const [
          SubtitleTrack(url: 'https://s/empty', lang: 'English'),
          SubtitleTrack(url: 'https://s/full', lang: 'English 2'),
        ]));
    final c = NativePlaybackController(
      plan: NativePlan(link.url, link.headers, link.subtitles, fireplayerSubtitles: true),
      host: NativePlaybackHost(
        updateWatchProgress: (_, {positionSeconds}) {},
        onPlaybackStateChanged: (_) {},
        onEpisodeFinished: () {},
        autoSkip: () => false,
        noteAutoSkipped: (_) {},
        onFailed: () {},
      ),
      prefs: prefs,
      fetchText: (url, headers) async {
        if (url.path == '/empty') return '1\n0:00:00.01 --> 0:00:04.99\n\n';
        if (url.path == '/full') return '1\n0:00:00.00 --> 0:00:09.00\nHello\n';
        throw StateError('$url');
      },
    );
    open.add(c);
    await c.start();
    return c;
  }

  Future<String> shown(NativePlaybackController c) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    return c.player.value!.value.caption.text;
  }

  test('off over Hindi, though there to be picked', () async {
    final c = await play(NativePlayerPrefs());
    expect(c.subtitleTracks, hasLength(2));
    expect(c.subtitle.value, isNull);
    expect(await shown(c), '');
  });

  test('Japanese audio brings English up; Hindi takes it away again', () async {
    final c = await play(NativePlayerPrefs());
    await c.selectAudioTrack('2');
    expect(c.subtitle.value, 'English');
    // The first file has no lines: the next English one is read.
    expect(await shown(c), 'Hello');
    await c.selectAudioTrack('1');
    expect(c.subtitle.value, isNull);
    expect(await shown(c), '');
  });

  test("a viewer who starts in Japanese has them from the start", () async {
    final c = await (() {
      noteViewerAudioPick(const AudioPick(language: 'ja', label: 'Japanese'));
      return play(NativePlayerPrefs());
    })();
    expect(c.audioChoice?.language, 'ja');
    expect(c.subtitle.value, 'English');
  });

  test('subtitles still loading when they are turned off stay off', () async {
    final c = await play(NativePlayerPrefs());
    final on = c.selectSubtitle('English 2');
    await c.selectSubtitle(null);
    await on;
    expect(await shown(c), '');
  });

  test("the viewer's own choice wins over the audio", () async {
    final on = await play(NativePlayerPrefs(subtitle: 'English 2'));
    expect(on.subtitle.value, 'English 2');
    final off = await play(NativePlayerPrefs(subtitle: 'off'));
    await off.selectAudioTrack('2');
    expect(off.subtitle.value, isNull);
    final other = await play(NativePlayerPrefs(subtitle: 'Hindi'));
    expect(other.subtitle.value, isNull);
  });
}
