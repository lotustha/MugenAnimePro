import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';

import 'content_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
  const setter = WallpaperSetter();

  /// Every call the Dart side made, answered by [answer].
  List<MethodCall> mock(Object? Function(MethodCall call) answer) {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(WallpaperSetter.channel, (call) async {
      calls.add(call);
      return answer(call);
    });
    return calls;
  }

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(WallpaperSetter.channel, null);
  });

  test('the channel and the wire names', () {
    expect(WallpaperSetter.channel.name, 'com.surajanime.watch/wallpaper');
    expect(WallpaperTarget.values.map((t) => t.name), ['home', 'lock', 'both']);
  });

  group('isSupported', () {
    test('true when Android says so', () async {
      final calls = mock((_) => true);
      expect(await setter.isSupported(), isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'isSupported');
      expect(calls.single.arguments, isNull);
    });

    test('false when Android says so', () async {
      mock((_) => false);
      expect(await setter.isSupported(), isFalse);
    });

    test('false when the platform throws', () async {
      final calls = mock((_) => throw PlatformException(code: 'dead'));
      expect(await setter.isSupported(), isFalse);
      expect(calls, hasLength(1));
    });

    test('false when the platform answers nothing, or not a bool', () async {
      mock((_) => null);
      expect(await setter.isSupported(), isFalse);
      mock((_) => 'yes');
      expect(await setter.isSupported(), isFalse);
    });

    test('false with no handler on the other side', () async {
      // MissingPluginException: a build without the Kotlin, or a hot restart
      // racing the registration.
      expect(await setter.isSupported(), isFalse);
    });

    test('false off Android, and the channel is never called', () async {
      final calls = mock((_) => true);
      for (final platform in TargetPlatform.values) {
        if (platform == TargetPlatform.android) continue;
        debugDefaultTargetPlatformOverride = platform;
        expect(await setter.isSupported(), isFalse, reason: '$platform');
      }
      expect(calls, isEmpty);
    });
  });

  group('setImage', () {
    test('one call with the path and the target’s wire name', () async {
      final calls = mock((_) => true);
      expect(await setter.setImage('/tmp/a.png', WallpaperTarget.both), isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'setImage');
      expect(calls.single.arguments, {'path': '/tmp/a.png', 'target': 'both'});
    });

    test('each target goes over as its name', () async {
      final calls = mock((_) => true);
      for (final t in WallpaperTarget.values) {
        await setter.setImage('/tmp/a.png', t);
      }
      expect(
          calls.map((c) => (c.arguments as Map)['target']), ['home', 'lock', 'both']);
    });

    test('false when the platform throws', () async {
      final calls =
          mock((_) => throw PlatformException(code: 'set_failed', message: 'x'));
      expect(await setter.setImage('/tmp/a.png', WallpaperTarget.home), isFalse);
      expect(calls, hasLength(1));
    });

    test('false when the platform answers false or nothing', () async {
      mock((_) => false);
      expect(await setter.setImage('/tmp/a.png', WallpaperTarget.home), isFalse);
      mock((_) => null);
      expect(await setter.setImage('/tmp/a.png', WallpaperTarget.home), isFalse);
    });

    test('false with no handler on the other side', () async {
      expect(await setter.setImage('/tmp/a.png', WallpaperTarget.lock), isFalse);
    });
  });

  test('the six lines', () {
    expect(wallpaperSetNoticeBody(WallpaperTarget.home), 'Home screen');
    expect(wallpaperSetNoticeBody(WallpaperTarget.lock), 'Lock screen');
    expect(wallpaperSetNoticeBody(WallpaperTarget.both), 'Home and lock screen');
    expect(wallpaperSetCaption(WallpaperTarget.home),
        'Wallpaper set on your home screen.');
    expect(wallpaperSetCaption(WallpaperTarget.lock),
        'Wallpaper set on your lock screen.');
    expect(wallpaperSetCaption(WallpaperTarget.both),
        'Wallpaper set on your home and lock screen.');
  });

  group('the pending marker', () {
    late GetStorage box;
    final t0 = DateTime(2026, 12, 4, 10);

    setUp(() async => box = await tempBox('wallpaper_set_marker'));

    test('the key and the age', () {
      expect(WallpaperSetMarker.key, 'wallpaper_set_pending_v1');
      expect(WallpaperSetMarker.maxAge, const Duration(minutes: 2));
    });

    test('write stores the target’s name and the time in milliseconds', () {
      WallpaperSetMarker.write(box, WallpaperTarget.both, now: t0);
      expect(box.read<dynamic>(WallpaperSetMarker.key),
          {'target': 'both', 'at': t0.millisecondsSinceEpoch});
    });

    test('write with no time uses the clock', () {
      final before = DateTime.now().millisecondsSinceEpoch;
      WallpaperSetMarker.write(box, WallpaperTarget.home);
      final at = (box.read<dynamic>(WallpaperSetMarker.key) as Map)['at'] as int;
      expect(at, greaterThanOrEqualTo(before));
      expect(at, lessThanOrEqualTo(DateTime.now().millisecondsSinceEpoch));
    });

    test('take within two minutes gives the target, once', () {
      for (final t in WallpaperTarget.values) {
        WallpaperSetMarker.write(box, t, now: t0);
        expect(
            WallpaperSetMarker.take(box,
                now: t0.add(const Duration(seconds: 119))),
            t);
        expect(box.hasData(WallpaperSetMarker.key), isFalse);
        expect(
            WallpaperSetMarker.take(box,
                now: t0.add(const Duration(seconds: 119))),
            isNull);
      }
    });

    test('take three minutes later gives nothing, and the key is gone', () {
      WallpaperSetMarker.write(box, WallpaperTarget.lock, now: t0);
      expect(
          WallpaperSetMarker.take(box, now: t0.add(const Duration(minutes: 3))),
          isNull);
      expect(box.hasData(WallpaperSetMarker.key), isFalse);
    });

    test('exactly two minutes old is too old', () {
      WallpaperSetMarker.write(box, WallpaperTarget.lock, now: t0);
      expect(
          WallpaperSetMarker.take(box, now: t0.add(WallpaperSetMarker.maxAge)),
          isNull);
      expect(box.hasData(WallpaperSetMarker.key), isFalse);
    });

    test('a marker dated far ahead of the clock is not believed', () {
      WallpaperSetMarker.write(box, WallpaperTarget.lock,
          now: t0.add(const Duration(days: 1)));
      expect(WallpaperSetMarker.take(box, now: t0), isNull);
      expect(box.hasData(WallpaperSetMarker.key), isFalse);
    });

    test('a clock that stepped back a second leaves the marker fresh', () {
      WallpaperSetMarker.write(box, WallpaperTarget.home, now: t0);
      expect(
          WallpaperSetMarker.take(box,
              now: t0.subtract(const Duration(seconds: 1))),
          WallpaperTarget.home);
    });

    test('clear removes it', () {
      WallpaperSetMarker.write(box, WallpaperTarget.home, now: t0);
      WallpaperSetMarker.clear(box);
      expect(box.hasData(WallpaperSetMarker.key), isFalse);
      expect(WallpaperSetMarker.take(box, now: t0), isNull);
      // Nothing there: still no throw.
      WallpaperSetMarker.clear(box);
    });

    test('nothing stored: nothing, and no throw', () {
      expect(WallpaperSetMarker.take(box, now: t0), isNull);
    });

    test('a malformed entry gives nothing, does not throw, and is removed', () {
      final at = t0.millisecondsSinceEpoch;
      final junk = <Object>[
        'x',
        42,
        <String>['lock'],
        <String, dynamic>{},
        <String, dynamic>{'target': 'lock'},
        <String, dynamic>{'at': at},
        <String, dynamic>{'target': 'lock', 'at': 'soon'},
        <String, dynamic>{'target': 'everywhere', 'at': at},
        <String, dynamic>{'target': 7, 'at': at},
      ];
      for (final value in junk) {
        box.write(WallpaperSetMarker.key, value);
        expect(WallpaperSetMarker.take(box, now: t0), isNull,
            reason: '$value');
        expect(box.hasData(WallpaperSetMarker.key), isFalse, reason: '$value');
      }
    });

    test('the time survives being read back as a double', () {
      // What a JSON file can hand back for a whole number.
      box.write(WallpaperSetMarker.key,
          {'target': 'both', 'at': t0.millisecondsSinceEpoch.toDouble()});
      expect(WallpaperSetMarker.take(box, now: t0), WallpaperTarget.both);
    });
  });
}
