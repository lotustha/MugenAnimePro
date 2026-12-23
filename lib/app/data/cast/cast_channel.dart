import 'dart:async';

import 'package:flutter/services.dart';

/// The native Google Cast bridge (android/.../CastBridge.kt). An interface
/// so the service can be tested with a fake.
abstract class CastPlatform {
  Stream<Map> get events;
  Future<bool> init();
  Future<void> startScan();
  Future<void> stopScan();
  Future<void> discover(bool on);
  Future<void> select(String deviceId);
  Future<void> end({bool stopTv = true});
  Future<void> setReceiverId(String id);
  Future<void> load(Map<String, Object?> media);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration to);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<void> setTracks(List<int> ids);
  Future<void> setTextScale(double scale);
  Future<void> refresh();
}

class MethodChannelCast implements CastPlatform {
  static const _methods = MethodChannel('app/cast');
  static const _events = EventChannel('app/cast/events');

  Stream<Map>? _stream;

  @override
  Stream<Map> get events => _stream ??= _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .cast<Map>()
      .asBroadcastStream();

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) =>
      _methods.invokeMethod<T>(method, args);

  @override
  Future<bool> init() async {
    try {
      return await _call<bool>('init') ?? false;
    } on MissingPluginException {
      return false; // not Android
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> startScan() => _call('startScan');
  @override
  Future<void> stopScan() => _call('stopScan');

  @override
  Future<void> discover(bool on) => _call('discover', {'on': on});
  @override
  Future<void> select(String deviceId) => _call('select', {'id': deviceId});
  @override
  Future<void> end({bool stopTv = true}) => _call('end', {'stopTv': stopTv});
  @override
  Future<void> setReceiverId(String id) => _call('setReceiverId', {'id': id});
  @override
  Future<void> load(Map<String, Object?> media) => _call('load', media);
  @override
  Future<void> play() => _call('play');
  @override
  Future<void> pause() => _call('pause');
  @override
  Future<void> stop() => _call('stop');
  @override
  Future<void> seek(Duration to) => _call('seek', {'ms': to.inMilliseconds});
  @override
  Future<void> setRate(double rate) => _call('setRate', {'rate': rate});
  @override
  Future<void> setVolume(double volume) =>
      _call('setVolume', {'volume': volume});
  @override
  Future<void> setTracks(List<int> ids) => _call('setTracks', {'ids': ids});
  @override
  Future<void> setTextScale(double scale) =>
      _call('setTextScale', {'scale': scale});
  @override
  Future<void> refresh() => _call('status');
}
