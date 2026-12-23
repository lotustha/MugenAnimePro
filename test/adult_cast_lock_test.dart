import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

import 'support/storage_probe.dart';

// Turning 18+ mode off while an episode of an 18+ title is on the TV: the
// cast is stopped and the TV leaves the app. Anything else on the TV, and
// the mode coming on, stop nothing. The same when the mode is off already
// and the title on the TV becomes known as 18+.

const _path = '/series/overflow/';

/// The cast SDK, recording every "end the session" it is asked for.
class _Tv implements CastPlatform {
  final _events = StreamController<Map>.broadcast();
  final ended = <bool>[];

  @override
  Stream<Map> get events => _events.stream;

  @override
  Future<bool> init() async => true;

  @override
  Future<void> end({bool stopTv = true}) async => ended.add(stopTv);

  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

CastMedia _media({bool isAdult = false, String titlePath = _path}) =>
    CastMedia(
      plan: const NativePlan('https://cdn.example/ep.m3u8', {}, []),
      title: 'Episode 1',
      series: 'Overflow',
      episodeLabel: 'E1',
      poster: '',
      episodeKey: '/episode/overflow-1x1/',
      titlePath: titlePath,
      isAdult: isAdult,
    );

void main() {
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;
  late _Tv tv;
  late CastService cast;

  setUpAll(() async {
    // The cast service keeps its remote's settings in the default box.
    useTempStorageDir('gs_adult_cast');
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v)
      ..setEnabled(true);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
    tv = _Tv();
    // Registered, so it follows the mode the way the running app does.
    cast = Get.put(CastService(platform: tv));
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    Get.reset();
  });

  test('an 18+ episode on the TV is stopped, and the TV leaves the app',
      () async {
    cast.media.value = _media(isAdult: true);
    mode.turnOff();
    await pumpEventQueue();
    expect(tv.ended, [true]);
  });

  test('an episode of a title on the known list is stopped the same',
      () async {
    titles.mark(_path, adult: true);
    cast.media.value = _media();
    mode.turnOff();
    await pumpEventQueue();
    expect(tv.ended, [true]);
  });

  test('an ordinary episode goes on playing', () async {
    cast.media.value = _media();
    mode.turnOff();
    await pumpEventQueue();
    expect(tv.ended, isEmpty);
    expect(await cast.stopLockedCast(), isFalse);
  });

  test('nothing on the TV: nothing is asked of it', () async {
    mode.turnOff();
    await pumpEventQueue();
    expect(tv.ended, isEmpty);
  });

  test('the mode coming on stops nothing', () async {
    mode.turnOff();
    await pumpEventQueue();
    cast.media.value = _media(isAdult: true);
    mode.setEnabled(true);
    await pumpEventQueue();
    expect(tv.ended, isEmpty);
    expect(await cast.stopLockedCast(), isFalse,
        reason: 'with the mode on nothing is locked');
  });

  test('a service that has been closed no longer follows the mode', () async {
    cast.media.value = _media(isAdult: true);
    await Get.delete<CastService>(force: true);
    mode.turnOff();
    await pumpEventQueue();
    expect(tv.ended, isEmpty);
  });

  group('the title on the TV becomes known as 18+ with the mode off', () {
    setUp(() async {
      mode.turnOff();
      await pumpEventQueue();
    });

    test('learned from its details or a refused comment call: it is stopped',
        () async {
      cast.media.value = _media();
      titles.mark(_path, adult: true);
      await pumpEventQueue();
      expect(tv.ended, [true]);
    });

    test('on the backend\'s list when it lands: it is stopped', () async {
      final listed = AdultTitles.memory(
        mode: mode,
        fetchKnown: () async => {
          'status': 'success',
          'paths': [_path],
        },
      );
      AdultTitles.debugInstance = listed;
      await Get.delete<CastService>(force: true);
      cast = Get.put(CastService(platform: tv));
      cast.media.value = _media();
      expect(tv.ended, isEmpty);

      await listed.refreshFromServer();
      await pumpEventQueue();
      expect(tv.ended, [true]);
    });

    test('another title becoming known stops nothing', () async {
      cast.media.value = _media();
      titles.mark('/series/some-other-title/', adult: true);
      await pumpEventQueue();
      expect(tv.ended, isEmpty);
    });

    test('nothing on the TV: nothing is asked of it', () async {
      titles.mark(_path, adult: true);
      await pumpEventQueue();
      expect(tv.ended, isEmpty);
    });

    test('a service that has been closed no longer follows the list',
        () async {
      cast.media.value = _media();
      await Get.delete<CastService>(force: true);
      titles.mark(_path, adult: true);
      await pumpEventQueue();
      expect(tv.ended, isEmpty);
    });
  });

  test('with the mode on, a title becoming known as 18+ stops nothing',
      () async {
    cast.media.value = _media();
    titles.mark(_path, adult: true);
    await pumpEventQueue();
    expect(tv.ended, isEmpty);
  });
}
