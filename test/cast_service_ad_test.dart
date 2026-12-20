import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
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
