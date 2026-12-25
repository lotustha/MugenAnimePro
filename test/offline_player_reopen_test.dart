import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/offline-player/controllers/offline_player_controller.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/storage_probe.dart';

// A phone's video decoder gives up now and then on a download that is whole
// and in a format it supports. The player opens it again by itself, where it
// was; only when that does not help is the viewer told.

final _decoder = PlatformException(
    code: 'VideoError',
    message: 'Video player had error B0.p: MediaCodecVideoRenderer error, '
        'index=0, format=Format(0), format_supported=YES');

/// One entry per player made: null opens, an error fails the opening.
class _Platform extends VideoPlayerPlatform {
  final opens = <Object?>[];
  final streams = <int, StreamController<VideoEvent>>{};
  final seeks = <(int, Duration)>[];
  final played = <int>[];
  final disposed = <int>[];
  int made = 0;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) => _make();
  @override
  Future<int?> create(DataSource dataSource) => _make();

  Future<int> _make() async {
    final id = ++made;
    final error = opens.isEmpty ? null : opens.removeAt(0);
    final s = streams[id] = StreamController<VideoEvent>();
    if (error == null) {
      s.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(minutes: 20),
        size: const Size(1280, 720),
      ));
    } else {
      s.addError(error);
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async => disposed.add(playerId);
  @override
  Future<void> play(int playerId) async => played.add(playerId);
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      seeks.add((playerId, position));
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  bool isAudioTrackSupportAvailable() => false;
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
}

class _Downloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;
  @override
  String? playingKey;
  @override
  VoidCallback? onPlayingDeleted;
  @override
  bool get isDownloadActive => false;
  List<String> missing = const [];
  ({int position, int duration})? saved;

  @override
  Future<Uri> playbackUrl(String key) async =>
      Uri.parse('http://127.0.0.1:1/master.m3u8');
  @override
  Future<String?> subtitlePathFor(String key) async => null;
  @override
  Future<List<String>> missingPlaybackFiles(String key) async => missing;
  @override
  ({int position, int duration})? watchPosition(String key) => saved;
  @override
  void saveWatchPosition(String key, int positionMs, int durationMs) =>
      saved = (position: positionMs, duration: durationMs);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Item extends Fake implements DownloadItem {
  @override
  String get key => 'b-1x2';
}

void main() {
  late _Platform platform;
  late _Downloads downloads;

  setUpAll(() async {
    useTempStorageDir('gs_offline_retry');
    await GetStorage.init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        SystemChannels.platform, (_) async => null);
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
    OfflinePlayerController.reopenDelays = const [
      Duration(milliseconds: 5),
      Duration(milliseconds: 10),
    ];
  });

  setUp(() {
    Get.reset();
    platform = _Platform();
    VideoPlayerPlatform.instance = platform;
    downloads = _Downloads();
    Get.put<DownloadService>(downloads);
  });
  tearDown(Get.reset);

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 150));

  Future<OfflinePlayerController> open() async {
    Get.routing.args = 'a-1x1';
    final c = Get.put(OfflinePlayerController());
    await settle();
    return c;
  }

  /// The player reaches [at], then its decoder gives up.
  Future<void> failAt(OfflinePlayerController c, Duration at,
      {bool playing = true}) async {
    final p = c.player!;
    p.value = p.value.copyWith(position: at, isPlaying: playing);
    platform.streams[platform.made]!.addError(_decoder);
    await settle();
  }

  test('partway: opened again where it was, with nothing said', () async {
    final c = await open();
    expect(c.ready.value, isTrue);
    await failAt(c, const Duration(minutes: 5));
    expect(c.error.value, isNull);
    expect(c.ready.value, isTrue);
    expect(platform.made, 2);
    expect(platform.disposed, [1]);
    expect(platform.seeks.last, (2, const Duration(minutes: 5)));
    expect(platform.played, [1, 2]);
  });

  test('on opening: tried again', () async {
    platform.opens.addAll([_decoder, null]);
    final c = await open();
    expect(c.error.value, isNull);
    expect(c.ready.value, isTrue);
    expect(platform.made, 2);
  });

  test('two tries, then the viewer is told', () async {
    platform.opens.addAll([_decoder, _decoder, _decoder, _decoder]);
    final c = await open();
    expect(platform.made, 3);
    expect(c.error.value, contains('could not read this download'));
  });

  test('failing at the same spot again and again ends in the message',
      () async {
    final c = await open();
    for (var i = 0; i < 3; i++) {
      await failAt(c, const Duration(minutes: 5));
    }
    expect(platform.made, 3);
    expect(c.error.value, contains('failed partway'));
  });

  test('a failure much further on has its own tries', () async {
    final c = await open();
    for (var i = 1; i <= 4; i++) {
      await failAt(c, Duration(minutes: 3 * i));
    }
    expect(platform.made, 5);
    expect(c.error.value, isNull);
  });

  test('files gone on opening: said at once', () async {
    downloads.missing = const ['video.m3u8'];
    final c = await open();
    expect(platform.made, 0);
    expect(c.error.value, contains('missing'));
  });

  test('files gone partway: said instead of trying again', () async {
    final c = await open();
    downloads.missing = const ['video.m3u8'];
    await failAt(c, const Duration(minutes: 5));
    expect(platform.made, 1);
    expect(c.error.value, contains('missing'));
  });

  test('moved to another episode while waiting: the old one stays shut',
      () async {
    final c = await open();
    c.player!.value =
        c.player!.value.copyWith(position: const Duration(minutes: 5));
    platform.streams[1]!.addError(_decoder);
    await Future<void>.delayed(Duration.zero);
    c.upNext.value = _Item();
    await c.playNext();
    await settle();
    expect(c.downloadKey, 'b-1x2');
    expect(platform.made, 2);
  });

  test('paused when it failed: comes back paused', () async {
    final c = await open();
    await failAt(c, const Duration(minutes: 5), playing: false);
    expect(platform.made, 2);
    expect(platform.played, [1]);
    expect(c.ready.value, isTrue);
  });

  test('paused, and the first try fails too: still comes back paused',
      () async {
    final c = await open();
    platform.opens.add(_decoder);
    await failAt(c, const Duration(minutes: 5), playing: false);
    expect(platform.made, 3);
    expect(platform.played, [1]);
    expect(c.ready.value, isTrue);
  });

  test('closed while waiting to try again: no player is made', () async {
    final c = await open();
    c.player!.value =
        c.player!.value.copyWith(position: const Duration(minutes: 5));
    platform.streams[1]!.addError(_decoder);
    await Future<void>.delayed(Duration.zero);
    await Get.delete<OfflinePlayerController>();
    await settle();
    expect(platform.made, 1);
  });
}
