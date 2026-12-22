import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';

final RegExp _origin = RegExp(r'^https?://[^/]+');
final RegExp _queryOrFragment = RegExp(r'[?#].*$', dotAll: true);
final RegExp _slashes = RegExp(r'/+');
final RegExp _leadingSlashes = RegExp(r'^/+');
final RegExp _trailingSlashes = RegExp(r'/+$');

/// The one spelling of a title's path or id, used for every write to and
/// read from [AdultTitles].
///
/// A path (anything with a `/`, the Hindi catalogue) is brought to the form
/// the backend keys its own 18+ list by: scheme and host dropped, query and
/// fragment cut, repeated slashes collapsed, lower case, one leading and one
/// trailing slash. So `https://host/series/Overflow?x=1` and
/// `/series//overflow/` are both `/series/overflow/`. A bare id (Sub/Dub,
/// `solo-leveling-9ebd7`) is only trimmed and lower-cased. Empty stays empty.
String adultTitleKey(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  if (!text.contains('/')) return text.toLowerCase();
  var path = text.replaceFirst(_origin, '').replaceFirst(_queryOrFragment, '');
  path = '/${path.replaceFirst(_leadingSlashes, '')}'.replaceAll(_slashes, '/');
  path = path.replaceFirst(_trailingSlashes, '');
  return '${path.toLowerCase()}/';
}

/// The paths in a `GET /adult/known` answer, in [adultTitleKey] form.
///
/// Null for anything but `{"status":"success","paths":[<strings>]}`: an error
/// body, a web page, a list with something that is not a string in it. Null
/// means "learned nothing", which is not the same as an empty list (the
/// backend's 18+ list is empty).
Set<String>? parseAdultKnown(Object? body) {
  if (body is! Map || body['status'] != 'success') return null;
  final paths = body['paths'];
  if (paths is! List) return null;
  final keys = <String>{};
  for (final path in paths) {
    if (path is! String) return null;
    final key = adultTitleKey(path);
    if (_usable(key)) keys.add(key);
  }
  return keys;
}

/// A key that names a title: not empty, and not the bare root a link with
/// only a query string collapses to.
bool _usable(String key) => key.isNotEmpty && key != '/';

/// The anime titles known to be 18+, so the app can keep them locked while
/// 18+ mode is off without asking the network first.
///
/// Two sets, both kept in memory and stored in GetStorage:
///
///  * the learned set: every title whose details said `isAdult`, whichever
///    mode was on at the time. A later details answer that says otherwise
///    takes the title out again.
///  * the server set: the backend's own list, fetched once per launch
///    ([refreshFromServer]) and replaced whole, so it follows what an admin
///    adds or removes.
///
/// A title in either set is adult. Storage is injected so the rules can be
/// tested without GetStorage's platform channel; the app uses [instance].
class AdultTitles {
  AdultTitles({
    required Object? Function(String key) read,
    required void Function(String key, Object? value) write,
    AdultMode? mode,
    Future<Object?> Function()? fetchKnown,
  })  : _write = write,
        _mode = mode,
        _fetchKnown = fetchKnown ?? _fetchFromBackend,
        _learned = _stored(read(learnedKey)),
        _server = _stored(read(serverKey));

  /// In memory only, over [box] (tests).
  factory AdultTitles.memory({
    Map<String, Object?>? box,
    AdultMode? mode,
    Future<Object?> Function()? fetchKnown,
  }) {
    final store = box ?? <String, Object?>{};
    return AdultTitles(
      read: (k) => store[k],
      write: (k, v) => store[k] = v,
      mode: mode,
      fetchKnown: fetchKnown,
    );
  }

  /// GetStorage key of the learned set: a list of keys.
  static const String learnedKey = 'adultTitlePaths';

  /// GetStorage key of the backend's list as last fetched.
  static const String serverKey = 'adultServerPaths';

  static AdultTitles? _instance;

  /// Builds [instance] from storage. Called by main right after
  /// `GetStorage.init()`, so no page reads storage for it while building.
  static AdultTitles load() => instance;

  /// [instance] if it has been loaded, without creating it. The details
  /// fetchers record through this, so a client built where GetStorage was
  /// never opened (tests, background isolates) does not try to open it.
  static AdultTitles? get loaded => _instance;

  /// The app-wide sets, backed by the default GetStorage box.
  static AdultTitles get instance => _instance ??= AdultTitles(
        read: (k) {
          try {
            return GetStorage().read(k);
          } catch (_) {
            return null;
          }
        },
        write: (k, v) {
          try {
            GetStorage().write(k, v);
          } catch (_) {}
        },
      );

  /// Replaces [instance] in tests; null goes back to the stored one.
  @visibleForTesting
  static set debugInstance(AdultTitles? titles) => _instance = titles;

  final void Function(String key, Object? value) _write;
  final AdultMode? _mode;
  final Future<Object?> Function() _fetchKnown;
  final Set<String> _learned;
  Set<String> _server;

  /// Goes up by one on every change to either set, so a page that is open
  /// can follow it from an `Obx`.
  final RxInt revision = 0.obs;

  bool _refreshed = false;
  Future<void>? _refreshing;

  static Set<String> _stored(Object? raw) => {
        if (raw is List)
          for (final entry in raw)
            if (_usable(adultTitleKey(entry.toString())))
              adultTitleKey(entry.toString()),
      };

  /// Whether [path] (a detail path or a Sub/Dub id, in any spelling) is
  /// known to be 18+.
  bool isAdult(String path) {
    final key = adultTitleKey(path);
    return key.isNotEmpty && (_learned.contains(key) || _server.contains(key));
  }

  /// Records what a details answer said about [path]. Only a real answer may
  /// say `adult: false`; that clears what was learned, but a title on the
  /// backend's list stays adult.
  void mark(String path, {required bool adult}) {
    final key = adultTitleKey(path);
    if (!_usable(key)) return;
    final changed = adult ? _learned.add(key) : _learned.remove(key);
    if (!changed) return;
    _write(learnedKey, _learned.toList());
    revision.value++;
  }

  /// Known 18+, and 18+ mode is off: this title stays closed.
  bool blocks(String path) =>
      isAdult(path) && !(_mode ?? AdultMode.instance).isOn;

  /// Fetches the backend's 18+ list, once per launch. Started by main when
  /// the server config is known and never waited on. A failure of any kind
  /// (no network, an older backend, an odd body) leaves the stored list as
  /// it was; a second call after a good answer does nothing.
  Future<void> refreshFromServer() {
    if (_refreshed) return Future<void>.value();
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    try {
      final paths = parseAdultKnown(await _fetchKnown());
      if (paths == null) return;
      _refreshed = true;
      if (setEquals(paths, _server)) return;
      _server = paths;
      _write(serverKey, paths.toList());
      revision.value++;
    } catch (e) {
      debugPrint('[adult] known list not refreshed: $e');
    }
  }

  /// `GET /adult/known` on a client for our own backend, read from the
  /// cached server config.
  static Future<Object?> _fetchFromBackend() async {
    final config = GetStorage().read('serverConfig');
    final base = config is Map ? config['hindiAnimeApi'] : null;
    if (base is! String || base.trim().isEmpty) {
      throw StateError('no backend url yet');
    }
    final dio = apiDio(BaseOptions(
      baseUrl: base.trim(),
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ));
    try {
      final response = await dio.get<Object?>('/adult/known');
      return response.data;
    } finally {
      dio.close();
    }
  }
}
