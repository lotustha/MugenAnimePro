import 'package:flutter/services.dart';

/// Runs a call against an [InAppWebViewController] whose platform side may
/// already be gone.
///
/// The player webview is keyed on the episode link, so advancing an episode,
/// switching server or leaving the page disposes the old `InAppWebView` and
/// with it the method channel that its controller talks to
/// (`com.pichillilorenzo/flutter_inappwebview_<n>`). Anything still holding
/// that controller — an `onLoadStop` body that awaited once and came back, a
/// fire-and-forget `ever()` listener pushing a setting into the page, a pause
/// on the way to another route — gets `MissingPluginException` from the
/// channel, which is not catchable by the caller unless the caller catches it.
///
/// Uncaught, each one is a fatal for a page the viewer has already left:
/// `evaluateJavascript` alone was 35 events across 30 users in the first day
/// of 14.10.07, from the second probe injection added with auto-skip. The
/// webview is gone and the call has nothing left to do, so swallowing it is
/// the whole correct behaviour.
///
/// Returns null when the call could not be made.
Future<T?> quietWebViewCall<T>(Future<T>? Function() call) async {
  try {
    return await call();
  } on MissingPluginException {
    // The webview this controller spoke for is disposed.
    return null;
  } on PlatformException {
    // Same thing, reported the other way round by the platform side.
    return null;
  }
}
