import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:suraj_anime/app/views/views/app_notice.dart';

/// Opens [url] outside the app without ever taking the app down with it.
///
/// Every `launchUrl` call in the app used to be bare, and Crashlytics caught
/// two different ways that killed us on the Discord invite alone:
/// `ACTIVITY_NOT_FOUND` (Android 11+ package visibility -- now also fixed with
/// a `<queries>` block in AndroidManifest.xml) and a `SecurityException`
/// permission denial from OEM link handlers. Both arrive as a PlatformException
/// out of a plugin, which is unhandled-async, which is a fatal crash.
///
/// The fallback chain matters: `externalApplication` is what we want (a real
/// browser), but where no browser is visible or the OEM blocks the hand-off,
/// `platformDefault` still resolves to a Custom Tab inside our own task.
Future<bool> openExternalUrl(
  String url, {
  String? failureMessage,
}) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme) {
    _notifyFailure(failureMessage);
    return false;
  }

  for (final mode in const [
    LaunchMode.externalApplication,
    LaunchMode.platformDefault,
  ]) {
    try {
      if (await launchUrl(uri, mode: mode)) return true;
    } catch (_) {
      // Try the next mode. The last failure falls through to the notice.
    }
  }

  _notifyFailure(failureMessage);
  return false;
}

void _notifyFailure(String? message) {
  AppNotice.show(
    title: 'Could not open link',
    message: message ?? 'No app on this device could open that link.',
    icon: Icons.link_off_rounded,
  );
}
