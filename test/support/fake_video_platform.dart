import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Stands in for ExoPlayer: every player it creates gets its own event
/// stream, a settable position, and a log of what was asked of it.
class FakeVideoPlatform extends VideoPlayerPlatform {
  /// Duration to report `initialized` with on create; null = never initialise.
  Duration? autoInitDuration;

  final created = <DataSource>[];
  final streams = <int, StreamController<VideoEvent>>{};
  final positions = <int, Duration>{};
  final seeks = <(int, Duration)>[];
  final disposed = <int>[];
  final speeds = <double>[];

  /// Whether this platform can list and pick audio tracks (ExoPlayer can; the
  /// platform interface's default is that it cannot).
  bool audioSupported = false;

  /// What a player reports as its audio tracks. Ids only mean something to
  /// the player they came from, as ExoPlayer's `group_track` ids do.
  List<VideoAudioTrack> Function(int playerId) audioTracksOf = (_) => const [];

  /// Same tracks, same ids, on every player.
  set audioTracks(List<VideoAudioTrack> tracks) =>
      audioTracksOf = (_) => tracks;

  /// When set, listing the tracks fails with it.
  Object? audioTracksError;

  /// When set, the tracks are only listed once this completes: the gap in a
  /// load between the player being ready and its tracks being known.
  Completer<void>? audioTracksGate;

  /// When set, picking a track fails with it.
  Object? selectAudioError;

  /// When set, a pick is taken at once but only answered when this completes
  /// (the Android plugin waits for ExoPlayer to report the change).
  Completer<void>? audioSelectGate;

  /// When set, a seek is taken at once but only answered, and the playhead
  /// only moved, when this completes: the round trip to the player. Seeks
  /// held by the same gate are answered in the order they were made.
  Completer<void>? seekGate;

  /// Every pick, as (player, track id).
  final audioSelections = <(int, String)>[];

  /// How often the tracks were asked for.
  int audioTrackRequests = 0;

  /// `play <player>` and `audio <player> <track>` in the order they arrived.
  final order = <String>[];
  int _next = 0;

  int get lastId => _next - 1;

  @override
  Future<void> init() async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand();

  @override
  Future<int?> create(DataSource dataSource) async => _create(dataSource);

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async =>
      _create(options.dataSource);

  int _create(DataSource ds) {
    final id = _next++;
    created.add(ds);
    // An onCancel of our own: without one, cancel() hands back a root-zone
    // future that fake_async never completes, and dispose() never finishes.
    streams[id] = StreamController<VideoEvent>(onCancel: () async {});
    positions[id] = Duration.zero;
    final d = autoInitDuration;
    if (d != null) emitInitialized(id, d);
    return id;
  }

  void emitInitialized(int id, Duration duration) =>
      streams[id]!.add(VideoEvent(
          eventType: VideoEventType.initialized,
          duration: duration,
          size: const Size(1920, 1080)));

  void emitError(int id) => streams[id]!
      .addError(PlatformException(code: 'VideoError', message: 'Source error'));

  void emitCompleted(int id) =>
      streams[id]!.add(VideoEvent(eventType: VideoEventType.completed));

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async => disposed.add(playerId);
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async => order.add('play $playerId');
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      speeds.add(speed);
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add((playerId, position));
    final gate = seekGate;
    if (gate != null) await gate.future;
    positions[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      positions[playerId] ?? Duration.zero;

  @override
  bool isAudioTrackSupportAvailable() => audioSupported;

  @override
  Future<List<VideoAudioTrack>> getAudioTracks(int playerId) async {
    audioTrackRequests++;
    await audioTracksGate?.future;
    final error = audioTracksError;
    if (error != null) throw error;
    String? picked;
    for (final s in audioSelections) {
      if (s.$1 == playerId) picked = s.$2;
    }
    return [
      for (final t in audioTracksOf(playerId))
        VideoAudioTrack(
          id: t.id,
          label: t.label,
          language: t.language,
          isSelected: picked == null ? t.isSelected : t.id == picked,
        ),
    ];
  }

  @override
  Future<void> selectAudioTrack(int playerId, String trackId) async {
    order.add('audio $playerId $trackId');
    final error = selectAudioError;
    if (error != null) throw error;
    audioSelections.add((playerId, trackId));
    await audioSelectGate?.future;
  }
}

const kFakeMaster = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080
1080/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1000000,RESOLUTION=854x480
480/index.m3u8
''';

/// Builds a controller over [p] with a no-op host and the 3-variant master,
/// starts it, and disposes it when the test ends. [p] must already be
/// `VideoPlayerPlatform.instance`; it initialises players itself, so
/// `autoInitDuration` is set to [duration].
Future<NativePlaybackController> startNativePlayer(
  FakeVideoPlatform p, {
  Duration duration = const Duration(seconds: 1400),
  SkipRange? intro,
  SkipRange? outro,
  List<SubtitleTrack> subtitles = const [],
  NativePlayerPrefs? prefs,
  void Function(NativePlayerPrefs prefs)? onPrefsChanged,
}) async {
  p.autoInitDuration = duration;
  final c = NativePlaybackController(
    plan: NativePlan('https://cdn.example/stream/master.m3u8',
        const {'Referer': 'https://megaplay.buzz/'}, subtitles),
    host: NativePlaybackHost(
      updateWatchProgress: (f, {positionSeconds}) {},
      onPlaybackStateChanged: (_) {},
      onEpisodeFinished: () {},
      autoSkip: () => false,
      noteAutoSkipped: (_) {},
      onFailed: () {},
    ),
    intro: intro,
    outro: outro,
    prefs: prefs,
    onPrefsChanged: onPrefsChanged,
    fetchText: (uri, headers) async => kFakeMaster,
  );
  addTearDown(c.dispose);
  await c.start();
  return c;
}
