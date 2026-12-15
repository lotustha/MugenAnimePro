import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/server_config.dart';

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
/// Storage is injected so the rules can be tested without GetStorage's
/// platform channel; the app uses [AdultMode.instance].
class AdultMode {
  AdultMode({
    required Object? Function(String key) read,
    required void Function(String key, Object? value) write,
  })  : _read = read,
        _write = write {
    enabled.value = _read(kAdultModeKey) == true;
  }

  final Object? Function(String key) _read;
  final void Function(String key, Object? value) _write;

  /// Reactive copy of the stored flag, for switches in the UI.
  final RxBool enabled = false.obs;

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
  bool get isOn => enabled.value;

  /// Whether the viewer has already answered the 18+ question.
  bool get asked => _read(kAdultModeAskedKey) == true;

  void setEnabled(bool on) {
    enabled.value = on;
    _write(kAdultModeKey, on);
  }

  /// Records the viewer's answer to the 18+ question: the choice and the
  /// fact that it was asked, so the question never comes back.
  void answer(bool on) {
    setEnabled(on);
    _write(kAdultModeAskedKey, true);
  }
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
