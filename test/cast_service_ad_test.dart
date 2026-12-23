import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';

class _FakeCast implements CastPlatform {
  final bus = StreamController<Map>.broadcast();
  @override
  Stream<Map> get events => bus.stream;
  final selected = <String>[];
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #init) return Future.value(true);
    if (i.memberName == #select) {
      selected.add(i.positionalArguments.first as String);
    }
    return Future<void>.value();
  }
}

class _Host implements CastHost {
  int ended = 0;
  bool allow = true;
  int asked = 0;
  @override
  Future<bool> castBeforeConnect() async {
    asked++;
    return allow;
  }

  @override
  void castSessionEnded(Duration at) => ended++;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// A host whose cast ad is still on screen until [gate] completes.
class _GatedHost implements CastHost {
  _GatedHost(this.gate);
  final Future<bool> gate;
  @override
  Future<bool> castBeforeConnect() => gate;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_cast_ad').path,
    );
    await GetStorage.init();
  });

  late _FakeCast platform;
  late CastService cast;
  late _Host host;
  const tv = CastDevice(id: 'tv-1', name: 'TV');

  setUp(() async {
    platform = _FakeCast();
    cast = CastService(platform: platform);
    host = _Host();
    cast.attachHost(host);
    await cast.start();
    platform.bus.add({
      'type': 'devices',
      'devices': [
        {'id': 'tv-1', 'name': 'TV'}
      ]
    });
    await pumpEventQueue();
  });

  // No connect timer may outlive its test (it would hold the run open).
  tearDown(() => cast.cancelConnect());

  Future<void> session(String state) async {
    platform.bus.add({'type': 'session', 'state': state, 'device': 'TV'});
    await pumpEventQueue();
  }

  test('the cast ad comes before connecting; declined, nothing connects',
      () async {
    host.allow = false;
    await cast.connectWhenReady(tv);
    expect(host.asked, 1);
    expect(platform.selected, isEmpty);
    host.allow = true;
    await cast.connectWhenReady(tv);
    expect(platform.selected, ['tv-1']);
  });

  group('from the picker\'s tap until the TV answers', () {
    test('a picked device is "starting", through the ad and the connect',
        () async {
      final gate = Completer<bool>();
      final waiting = _GatedHost(gate.future);
      cast.attachHost(waiting);
      final tap = cast.connectWhenReady(tv);
      await pumpEventQueue();
      // The ad is still up: nothing is selected, but the page already says
      // it is on its way to the TV.
      expect(cast.starting, isTrue);
      expect(cast.connectingTo.value, 'TV');
      expect(platform.selected, isEmpty);
      gate.complete(true);
      await tap;
      expect(platform.selected, ['tv-1']);
      await session('connecting');
      expect(cast.starting, isTrue);
      await session('connected');
      expect(cast.starting, isFalse);
      expect(cast.connectingTo.value, isNull);
      expect(cast.connectProblem.value, isNull);
    });

    test('a declined cast ad leaves nothing starting', () async {
      host.allow = false;
      await cast.connectWhenReady(tv);
      expect(cast.starting, isFalse);
      expect(cast.connectProblem.value, isNull);
    });

    test('a TV that refuses takes the card down and says why', () async {
      await cast.connectWhenReady(tv);
      await session('connecting');
      await session('failed');
      expect(cast.starting, isFalse);
      expect(cast.connectProblem.value, contains('Could not connect to TV'));
    });

    test('a stray "no session" report before the connect changes nothing',
        () async {
      final gate = Completer<bool>();
      cast.attachHost(_GatedHost(gate.future));
      final tap = cast.connectWhenReady(tv);
      await session('ended');
      expect(cast.starting, isTrue);
      gate.complete(false);
      await tap;
    });

    test('Cancel on the card ends the attempt without a complaint', () async {
      await cast.connectWhenReady(tv);
      await session('connecting');
      await cast.cancelConnect();
      expect(cast.starting, isFalse);
      expect(cast.session.value, CastSessionState.none);
      await session('ended');
      expect(cast.connectProblem.value, isNull);
    });

    testWidgets('a TV that never answers is given up on', (tester) async {
      final p = _FakeCast();
      final c = CastService(platform: p);
      await c.start();
      await c.connect(tv);
      expect(c.starting, isTrue);
      await tester
          .pump(CastService.connectTimeout + const Duration(seconds: 1));
      expect(c.starting, isFalse);
      expect(c.connectProblem.value, contains('did not answer'));
      expect(c.session.value, isNot(CastSessionState.connecting));
    });
  });

  test('a session dropped during an ad is not the viewer stopping', () async {
    await cast.connect(tv);
    await session('connected');
    platform.selected.clear();
    await cast.duringAd(() async {
      await session('ended');
      return true;
    });
    await pumpEventQueue();
    expect(host.ended, 0, reason: 'the phone must not take over');
    expect(platform.selected, ['tv-1'], reason: 'the same TV is reconnected');
  });

  test('a session ended outside an ad hands back to the phone', () async {
    await cast.connect(tv);
    await session('connected');
    platform.selected.clear();
    await session('ended');
    expect(host.ended, 1);
    expect(platform.selected, isEmpty);
  });
}
