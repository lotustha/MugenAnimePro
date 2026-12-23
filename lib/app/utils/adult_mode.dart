import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';

/// GetStorage key for the viewer's 18+ mode choice. Absent means OFF.
const String kAdultModeKey = 'adultModeEnabled';

/// GetStorage key set once the viewer has been asked the 18+ question, on the
/// onboarding page or by the one-time sheet on home. Never cleared.
const String kAdultModeAskedKey = 'adultModeAsked';

/// The query parameter our backend reads. Sent only when 18+ mode is ON; with
/// nothing sent the server leaves adult titles out.
const String kAdultQueryParam = 'adult';

/// The 18+ mode flag: one GetStorage key, OFF by default.
///
/// Turning it OFF is free ([turnOff]). Turning it ON has one door,
/// [turnOnWith], which stores ON only after the phone's own lock confirmed
/// the viewer; the app reaches it through `unlockAdultMode`
/// (adult_mode_actions.dart) and nothing else may. The plain setters are for
/// tests.
///
/// Storage is injected so the rules can be tested without GetStorage's
/// platform channel; the app uses [AdultMode.instance].
class AdultMode {
  AdultMode({
    required Object? Function(String key) read,
    required void Function(String key, Object? value) write,
  })  : _read = read,
        _write = write {
    _enabled.value = _read(kAdultModeKey) == true;
  }

  final Object? Function(String key) _read;
  final void Function(String key, Object? value) _write;

  /// The flag in memory. Written only by [_store], so the one way to ON
  /// stays [turnOnWith].
  final RxBool _enabled = false.obs;

  /// The flag for the rest of the app: read it (an `Obx` follows it) and
  /// listen to it (`ever`), but it has no way to set it.
  late final AdultModeFlag enabled = AdultModeFlag._(_enabled);

  static AdultMode? _instance;

  /// Builds [instance] from storage. Called by main right after
  /// `GetStorage.init()`, before any request can go out.
  static AdultMode load() => instance;

  /// [instance] if it has been loaded, without creating it. The interceptor
  /// uses this so a Dio built where GetStorage was never opened (tests,
  /// background isolates) does not try to open it on a request.
  static AdultMode? get loaded => _instance;

  /// The app-wide flag backed by the default GetStorage box (which main
  /// initialises before anything reads this).
  static AdultMode get instance => _instance ??= AdultMode(
        read: (k) => GetStorage().read(k),
        write: (k, v) => GetStorage().write(k, v),
      );

  /// Replaces [instance] in tests; null goes back to the GetStorage one.
  @visibleForTesting
  static set debugInstance(AdultMode? mode) => _instance = mode;

  /// Whether 18+ mode is on. Read per request by [AdultModeInterceptor], so
  /// it is the in-memory value, not a storage read.
  bool get isOn => _enabled.value;

  /// Whether the viewer has already answered the 18+ question.
  bool get asked => _read(kAdultModeAskedKey) == true;

  void _store(bool on) {
    _enabled.value = on;
    _write(kAdultModeKey, on);
  }

  /// Turns the mode off. Needs no confirming.
  void turnOff() => _store(false);

  /// Records that the viewer has answered the 18+ question, so it never
  /// comes back. Says nothing about which answer it was.
  void markAsked() => _write(kAdultModeAskedKey, true);

  /// Turns the mode on if, and only if, [unlock] answers
  /// [DeviceLockResult.success]. The flag is stored the moment it does,
  /// before the caller gets the answer back. Any other answer, or a throw
  /// (told as [DeviceLockResult.unavailable]), leaves the mode as it was.
  Future<DeviceLockResult> turnOnWith(
      Future<DeviceLockResult> Function() unlock) async {
    DeviceLockResult result;
    try {
      result = await unlock();
    } catch (_) {
      result = DeviceLockResult.unavailable;
    }
    if (result == DeviceLockResult.success) _store(true);
    return result;
  }

  /// Sets the flag with no confirming. Tests only: app code turns the mode
  /// on through `unlockAdultMode` and off through [turnOff].
  @visibleForTesting
  void setEnabled(bool on) => _store(on);

  /// The choice plus "asked", with no confirming. Tests only.
  @visibleForTesting
  void answer(bool on) {
    _store(on);
    markAsked();
  }
}

/// [AdultMode]'s flag as everything outside this file gets it: the value,
/// reactive, with no setter. Handed to `ever` and read in an `Obx` like the
/// `RxBool` behind it.
class AdultModeFlag implements RxInterface<bool> {
  AdultModeFlag._(this._flag);

  final RxBool _flag;

  /// Whether 18+ mode is on. Read in an `Obx`, the widget follows it.
  bool get value => _flag.value;

  @override
  bool get canUpdate => _flag.canUpdate;

  @override
  void addListener(GetStream<bool> rxGetx) => _flag.addListener(rxGetx);

  /// The flag lives as long as the app does: closing it from outside would
  /// stop every page following it, so this does nothing.
  @override
  void close() {}

  @override
  StreamSubscription<bool> listen(
    void Function(bool event) onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _flag.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  /// Tells the listeners the value again, unchanged. Tests only.
  @visibleForTesting
  void refresh() => _flag.refresh();
}

/// Whether [uri] goes to the same host as [backendBase] (the server config's
/// `hindiAnimeApi`). Hosts compare case-insensitively; a missing or unparsable
/// base matches nothing.
bool isBackendRequest(Uri uri, String? backendBase) {
  if (backendBase == null || backendBase.trim().isEmpty) return false;
  final base = Uri.tryParse(backendBase.trim());
  if (base == null || base.host.isEmpty || uri.host.isEmpty) return false;
  if (uri.host.toLowerCase() != base.host.toLowerCase()) return false;
  // A base with a path (the Sub/Dub service shares its host with others)
  // only covers requests under that path.
  final prefix = base.path.endsWith('/')
      ? base.path.substring(0, base.path.length - 1)
      : base.path;
  return prefix.isEmpty ||
      uri.path == prefix ||
      uri.path.startsWith('$prefix/');
}

/// Adds `adult=1` to every request bound for our own backend while 18+ mode
/// is ON. With the mode OFF, or for any other host (AniList, MugenStream,
/// video hosts), the request goes out untouched.
///
/// Built into every [apiDio] client, so a new backend call never has to
/// remember the flag.
class AdultModeInterceptor extends Interceptor {
  AdultModeInterceptor({
    required bool Function() isOn,
    required String? Function() backendBase,
    String? Function()? subDubBase,
  })  : _isOn = isOn,
        _backendBase = backendBase,
        _subDubBase = subDubBase;

  /// The app's interceptor: the shared [AdultMode] flag and the backend url
  /// from the cached server config. A flag not yet loaded, or any failure
  /// reading the config, means "add nothing". The flag is checked first, so
  /// with the mode OFF (the default) storage is never touched per request.
  factory AdultModeInterceptor.live() => AdultModeInterceptor(
        isOn: () => AdultMode.loaded?.isOn ?? false,
        backendBase: () {
          try {
            final config = GetStorage().read('serverConfig');
            final raw = config is Map ? config['hindiAnimeApi'] : null;
            return raw is String ? raw : null;
          } catch (_) {
            return null;
          }
        },
        subDubBase: () {
          try {
            final config = GetStorage().read('serverConfig');
            final raw = config is Map ? config['anikotoApi'] : null;
            return raw is String && raw.trim().isNotEmpty
                ? raw
                : ServerConfig.defaultAnikotoApi;
          } catch (_) {
            return ServerConfig.defaultAnikotoApi;
          }
        },
      );

  final bool Function() _isOn;
  final String? Function() _backendBase;
  final String? Function()? _subDubBase;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_isOn() &&
        (isBackendRequest(options.uri, _backendBase()) ||
            isBackendRequest(options.uri, _subDubBase?.call()))) {
      options.queryParameters = {
        ...options.queryParameters,
        kAdultQueryParam: '1',
      };
    }
    handler.next(options);
  }
}
