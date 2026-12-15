import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/server_config.dart';

/// Dart side of the screenshot/recording block (FLAG_SECURE).
///
/// The block covers the player pages only — the online watch page and the
/// offline player — not the whole app: browsing, lists and chat can be
/// screenshotted and cast, the video cannot. Each player page [acquire]s
/// the block while it is on screen and [release]s it on close; the flag is
/// raised on the first holder and cleared on the last, so a player pushed
/// over another player (offline over online) never unprotects the one
/// underneath when it closes.
///
/// The server kill-switch still applies: `secureScreen: false` in the
/// Firestore appConfig (read off the cached `serverConfig`, like every
/// other flag) makes [acquire] a no-op. Absent means blocked.
///
/// **Parked since 2026-09-03**: [enabled] is false, so nothing here raises
/// anything and screen recording works on the player too. See [enabled].
class SecureScreen {
  SecureScreen._();

  /// Master switch. False means the app never raises FLAG_SECURE, whatever
  /// the config says.
  ///
  /// Turned off 2026-09-03 on request — users are to be able to record the
  /// screen everywhere, including the player. The machinery below is left
  /// whole rather than deleted so re-arming is this one word; the released
  /// builds that predate that flip are covered by `secureScreen: false` in
  /// the Firestore appConfig, which was set at the same time.
  ///
  /// Not a const: the tests below drive both states through [acquire].
  static bool enabled = false;

  static const MethodChannel channel =
      MethodChannel('com.surajanime.watch/secure_screen');

  static int _holders = 0;

  /// Whether the config says the player should be protected. Overridable
  /// so tests can drive [acquire] without GetStorage.
  @visibleForTesting
  static bool Function() readConfiguredSecure = _configuredSecure;

  static bool _configuredSecure() {
    final raw = GetStorage().read('serverConfig');
    if (raw == null) return true;
    return ServerConfig.fromJson(Map<String, dynamic>.from(raw)).secureScreen;
  }

  /// Number of player pages currently holding the block (test hook).
  @visibleForTesting
  static int get holders => _holders;

  @visibleForTesting
  static void resetForTest() => _holders = 0;

  /// A player page came on screen: raise the block (config permitting) if
  /// this is the first holder.
  static Future<void> acquire() async {
    if (!enabled) return;
    _holders++;
    if (_holders == 1 && readConfiguredSecure()) await apply(true);
  }

  /// A player page left: clear the block once nobody is left holding it.
  static Future<void> release() async {
    if (_holders == 0) return;
    _holders--;
    if (_holders == 0) await apply(false);
  }

  /// Adds (true) or clears (false) FLAG_SECURE on the activity window.
  ///
  /// Never throws: on platforms without the handler (web, iOS, tests) the
  /// window simply stays as it is.
  static Future<void> apply(bool secure) async {
    try {
      await channel.invokeMethod('setSecure', secure);
    } on PlatformException {
      // Native side declined; the flag keeps its current state.
    } on MissingPluginException {
      // No Android activity behind us.
    }
  }
}
