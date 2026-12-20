import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether this device is a phone, judged on the shortest side so the answer
/// does not change when the screen rotates.
///
/// Deliberately not the `Responsive` extension: orientation is applied at
/// startup and from controllers, neither of which has a BuildContext.
bool get isPhoneDevice {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return size.shortestSide < 600;
}

/// The app's resting orientation.
///
/// Phones are held upright everywhere -- home, lists, detail, settings. None of
/// those screens is designed sideways: a phone in landscape is a 832dp-wide,
/// 384dp-tall window, which reads as a tablet to any width-based rule and gives
/// the home shell a navigation rail taller than the screen it sits in.
///
/// Tablets are left free. They are wide in both directions and their layouts
/// are built for it.
///
/// The exceptions are the player pages. The watch page is free to turn for as
/// long as it is open ([allowWatchRotation]) and sideways only in fullscreen
/// ([allowFullscreenRotation]); leaving fullscreen goes back to free rotation,
/// not to this. The offline player is sideways throughout. This is restored
/// when a player page closes.
Future<void> applyRestingOrientation() {
  return SystemChrome.setPreferredOrientations(
    isPhoneDevice
        ? const [DeviceOrientation.portraitUp]
        : const [
            DeviceOrientation.portraitUp,
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
  );
}

/// Frees the screen while the watch page is open.
///
/// The watch page is the one screen designed to be held either way, and turning
/// the phone IS how you make the video big. It cannot rely on the player
/// reporting its own fullscreen: the abyss-family embeds run inside a wrapper
/// iframe, cross-origin, and their fullscreen never reaches onEnterFullscreen —
/// so under the resting portrait lock those viewers had no way to fill the
/// screen at all, where before the lock they simply turned the phone.
///
/// Restored to [applyRestingOrientation] when the page closes, so the rest of
/// the app stays upright -- and asked for again when the embed leaves its own
/// fullscreen, or when Downloads (and the offline player it can open) closes
/// over the page, since the page is still open then.
Future<void> allowWatchRotation() {
  return SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
}

/// Turns the screen for fullscreen video, on any device.
///
/// This is the only place in the app that asks for landscape, which is what
/// makes the resting rule above hold everywhere else.
Future<void> allowFullscreenRotation() {
  return SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
}
