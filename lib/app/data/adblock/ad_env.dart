import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ad_failure.dart';

/// What the phone says about its network when an ad fails: the Private DNS
/// mode, the provider (mapped on the device; the hostname is dropped here),
/// and the network type.
class AdEnv {
  const AdEnv({
    this.dnsMode = 'unknown',
    this.dnsProvider,
    this.networkType = 'other',
  });

  /// `off | opportunistic | hostname | unknown`.
  final String dnsMode;

  /// A [kKnownDnsProviders] label or `other`; null unless mode is hostname.
  final String? dnsProvider;

  /// `wifi | cellular | ethernet | vpn | none | other`.
  final String networkType;

  bool get online => networkType != 'none';

  static const unknown = AdEnv();
}

/// The Android side (MainActivity, channel `app/ad_env`). Cheap, so it is
/// asked once per ad attempt; anything that goes wrong reads as [AdEnv.unknown].
class AdEnvChannel {
  AdEnvChannel._();

  static const _channel = MethodChannel('app/ad_env');

  /// Test seam.
  @visibleForTesting
  static Future<AdEnv> Function()? debugRead;

  @visibleForTesting
  static Future<bool> Function()? debugOpenSettings;

  static Future<AdEnv> read() async {
    final seam = debugRead;
    if (seam != null) return seam();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return AdEnv.unknown;
    }
    try {
      final raw = await _channel
          .invokeMapMethod<String, Object?>('state')
          .timeout(const Duration(seconds: 1));
      if (raw == null) return AdEnv.unknown;
      final mode = raw['mode'] is String ? raw['mode'] as String : 'unknown';
      final host = raw['host'] is String ? raw['host'] as String : null;
      final net = raw['network'] is String ? raw['network'] as String : 'other';
      return AdEnv(
        dnsMode: const {'off', 'opportunistic', 'hostname'}.contains(mode)
            ? mode
            : 'unknown',
        dnsProvider: mode == 'hostname' ? dnsProviderOf(host) : null,
        networkType: const {'wifi', 'cellular', 'ethernet', 'vpn', 'none'}
                .contains(net)
            ? net
            : 'other',
      );
    } catch (_) {
      return AdEnv.unknown;
    }
  }

  /// Opens the network settings, where Private DNS lives (Android has no
  /// public intent for the Private DNS page itself), else the main Settings.
  static Future<bool> openNetworkSettings() async {
    final seam = debugOpenSettings;
    if (seam != null) return seam();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}
