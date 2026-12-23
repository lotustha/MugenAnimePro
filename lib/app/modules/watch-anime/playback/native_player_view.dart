import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:video_player/video_player.dart';

import 'device_levels.dart';
import 'native_playback_controller.dart';
import 'native_player_controls.dart';
import 'native_player_gestures.dart';
import 'native_player_host_ui.dart';
import 'player_caption.dart';

/// The native player on the watch page: the video, its subtitles and
/// [NativePlayerControls] over it (top bar, transport, bottom bar, the white
/// loading ring). Fills whatever box the page gives it; [hostUi] carries the
/// page's title and actions into the top bar. The up-next card is still drawn
/// above it by the host.
class NativePlayerView extends StatelessWidget {
  const NativePlayerView({
    super.key,
    required this.player,
    required this.hostUi,
    required this.controlsVisible,
    required this.onToggleControls,
    required this.onInteract,
    this.gestureClock = defaultPlayerGestureClock,
    this.levels = const PluginDeviceLevels(),
  });

  final NativePlaybackController player;
  final NativePlayerHostUi hostUi;
  final RxBool controlsVisible;
  final VoidCallback onToggleControls;
  final VoidCallback onInteract;

  /// Tap timing for the gesture layer; tests pass the fake clock.
  final Duration Function() gestureClock;

  /// Brightness and volume for the fullscreen swipes.
  final DeviceLevels levels;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      // Pure black behind the video.
      color: Colors.black,
      child: Obx(() {
        final video = player.player.value;
        final visible = controlsVisible.value;
        // Before the first controller exists: the ring and the top bar, so
        // Back works while the stream is still being found.
        if (video == null) {
          return NativePlayerControls(
            player: player,
            value: const VideoPlayerValue.uninitialized(),
            hostUi: hostUi,
            visible: visible,
            onToggle: onToggleControls,
            onInteract: onInteract,
            gestureClock: gestureClock,
            levels: levels,
          );
        }
        return _VideoValueBuilder(
          // Keyed by controller: a quality switch swaps it, and the old
          // texture must not be drawn after its controller is disposed.
          key: ObjectKey(video),
          video: video,
          builder: (context, value) {
            final ready = value.isInitialized;
            final caption = value.caption.text;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (ready)
                  ClipRect(
                    child: SizedBox.expand(
                      // Its own Obx: this builder runs outside the outer one.
                      child: Obx(() => FittedBox(
                            fit: player.fit.value.boxFit,
                            child: SizedBox(
                              width: value.size.width > 0
                                  ? value.size.width
                                  : 1920,
                              height: value.size.height > 0
                                  ? value.size.height
                                  : 1080,
                              child: VideoPlayer(video),
                            ),
                          )),
                    ),
                  ),
                if (ready && caption.isNotEmpty)
                  Obx(() => PlacedCaption(
                        video: value.size,
                        fit: player.fit.value.boxFit,
                        controlsVisible: visible,
                        child: PlayerCaption(player, caption),
                      )),
                // Also while loading: the ring sits in its centre circle,
                // and the top bar's Back is there before the first frame.
                NativePlayerControls(
                  player: player,
                  value: value,
                  // The scrubber alone follows every position report.
                  live: video,
                  hostUi: hostUi,
                  visible: visible,
                  onToggle: onToggleControls,
                  onInteract: onInteract,
                  gestureClock: gestureClock,
                  levels: levels,
                ),
              ],
            );
          },
        );
      }),
    );
  }
}

/// Builds from [video]'s value, again only when something drawn from it has
/// changed.
///
/// While it plays the player reports its position every 100 ms. Everything
/// built here shows whole seconds, so building on every report (as a
/// `ValueListenableBuilder` does) built the whole overlay ten times a second
/// for nothing, hidden or not. The scrubber, which does move with every
/// report, listens for itself (`NativePlayerControls.live`).
class _VideoValueBuilder extends StatefulWidget {
  const _VideoValueBuilder({
    super.key,
    required this.video,
    required this.builder,
  });

  final VideoPlayerController video;
  final Widget Function(BuildContext context, VideoPlayerValue value) builder;

  @override
  State<_VideoValueBuilder> createState() => _VideoValueBuilderState();
}

class _VideoValueBuilderState extends State<_VideoValueBuilder> {
  late Object _shown = _drawn(widget.video.value);

  /// Every part of the value the video box, the caption and the controls draw
  /// from. A field they come to read and that is missing here goes stale on
  /// screen. The countdown is its own entry: it turns on whole seconds LEFT,
  /// which need not fall on a whole second of position.
  static Object _drawn(VideoPlayerValue v) => (
        v.isInitialized,
        v.isPlaying,
        v.isBuffering,
        v.size,
        v.duration,
        v.caption.text,
        v.position.inSeconds,
        nextEpisodeCountdown(v.position, v.duration),
      );

  @override
  void initState() {
    super.initState();
    widget.video.addListener(_onValue);
  }

  @override
  void didUpdateWidget(_VideoValueBuilder old) {
    super.didUpdateWidget(old);
    if (old.video != widget.video) {
      old.video.removeListener(_onValue);
      widget.video.addListener(_onValue);
    }
  }

  @override
  void dispose() {
    widget.video.removeListener(_onValue);
    super.dispose();
  }

  void _onValue() {
    final drawn = _drawn(widget.video.value);
    if (drawn == _shown) return;
    setState(() => _shown = drawn);
  }

  @override
  Widget build(BuildContext context) {
    // The value as it is now, not as of the last change above: a build the
    // parent asked for (the controls coming up) shows the current position.
    final value = widget.video.value;
    _shown = _drawn(value);
    return widget.builder(context, value);
  }
}

/// The caption text at the viewer's size and with the background they chose:
/// see [PlayerCaptionText]. Follows both settings live.
class PlayerCaption extends StatelessWidget {
  const PlayerCaption(this.player, this.text, {super.key});

  final NativePlaybackController player;
  final String text;

  @override
  Widget build(BuildContext context) => Obx(() => PlayerCaptionText(
        text,
        fontSize: player.subtitleSize.value.fontSize,
        background: player.subtitleBackground.value,
      ));
}
