import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:suraj_anime/app/utils/webview_calls.dart';

/// What the watch controller drives to play, pause and seek the episode on
/// screen. The web player and the native player each implement it; the
/// controller (and through it the watch-party follow engine) never knows which
/// one is active.
abstract class PlaybackSurface {
  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(int seconds);

  /// The player's current time in whole seconds, null until it has reported one.
  int? get playheadSeconds;

  bool get paused;

  /// False when the video cannot be reached (wrapped cross-origin embeds).
  bool get canSeek;
}

/// Today's webview behaviour: JavaScript against the page's `<video>`. State
/// comes from the controller's bridge-fed values, passed in as callbacks.
class WebPlaybackSurface implements PlaybackSurface {
  WebPlaybackSurface({
    required this.webView,
    required this.playhead,
    required this.isPaused,
    required this.isSeekable,
  });

  final InAppWebViewController? Function() webView;
  final int? Function() playhead;
  final bool Function() isPaused;
  final bool Function() isSeekable;

  @override
  Future<void> seekTo(int seconds) async {
    await quietWebViewCall(() => webView()?.evaluateJavascript(
        source: "(function(){var v=document.querySelector('video');"
            "if(v){v.currentTime=$seconds;}})();"));
  }

  @override
  Future<void> pause() async {
    await quietWebViewCall(() => webView()?.evaluateJavascript(
        source: "document.querySelector('video')?.pause();"));
  }

  @override
  Future<void> play() async {
    await quietWebViewCall(() => webView()?.evaluateJavascript(
        source: "document.querySelector('video')?.play();"));
  }

  @override
  int? get playheadSeconds => playhead();

  @override
  bool get paused => isPaused();

  @override
  bool get canSeek => isSeekable();
}

/// The surface-delegating half of `PartyFollowTarget`, split out of the watch
/// controller so the delegation is testable without its heavy dependencies.
/// The host supplies [activeSurface]; null means nothing can be driven.
mixin PlaybackSurfaceDriver {
  PlaybackSurface? get activeSurface;
  set activeSurface(PlaybackSurface? value);

  int? get playheadSeconds => activeSurface?.playheadSeconds;

  bool get paused => activeSurface?.paused ?? false;

  bool get canSeek => activeSurface?.canSeek ?? false;

  Future<void> seekTo(int seconds) async => activeSurface?.seekTo(seconds);

  Future<void> pause() async => activeSurface?.pause();

  Future<void> play() async => activeSurface?.play();
}
