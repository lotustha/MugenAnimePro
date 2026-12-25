// The plugin keeps its channel and codec out of its public library.
// ignore_for_file: implementation_imports, invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member, overridden_fields
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';

/// Reads an ad error whose text is missing.
///
/// On some Huawei devices the ads SDK reports a failed load with no domain.
/// The plugin (9.1.0, and 9.2.0) reads it as a non-null String and throws
/// inside its channel, so `onAdFailedToLoad` never runs: the ad looked as if
/// it was loading for good, nothing retried, and an unlock waited out its
/// whole limit (Crashlytics 37d04a13).
class LenientAdMessageCodec extends AdMessageCodec {
  // AdMessageCodec's own type bytes for the two errors.
  static const _loadAdError = 133;
  static const _adError = 139;

  @override
  dynamic readValueOfType(dynamic type, ReadBuffer buffer) {
    if (type != _loadAdError && type != _adError) {
      return super.readValueOfType(type, buffer);
    }
    final int code = readValue(buffer) as int? ?? 0;
    final String domain = readValue(buffer) as String? ?? '';
    final String message = readValue(buffer) as String? ?? '';
    if (type == _adError) return AdError(code, domain, message);
    return LoadAdError(
        code, domain, message, readValue(buffer) as ResponseInfo?);
  }
}

class _LenientAdInstanceManager extends AdInstanceManager {
  _LenientAdInstanceManager() : super(_name);

  static const _name = 'plugins.flutter.io/google_mobile_ads';

  // Set before the parent's constructor puts its handler on it.
  @override
  final MethodChannel channel =
      MethodChannel(_name, StandardMethodCodec(LenientAdMessageCodec()));
}

/// Has the ads plugin read its messages with [LenientAdMessageCodec]. Call it
/// before anything else is asked of the plugin.
void useLenientAdErrors() {
  if (instanceManager is _LenientAdInstanceManager) return;
  instanceManager = _LenientAdInstanceManager();
}
