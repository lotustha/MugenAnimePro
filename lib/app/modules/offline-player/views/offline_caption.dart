import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_caption.dart';
import 'package:video_player/video_player.dart';

/// Whether the viewer turned the black box behind captions on in the
/// streaming player, which keeps its settings in [box]. The offline page has
/// no switch of its own. Off unless they turned it on.
bool offlineCaptionBackground(GetStorage box) =>
    NativePlayerPrefs.load(box).subtitleBackground;

/// The captions of the offline page: the line [player] is at, redrawn
/// whenever the player reports anything new (the playhead moving on, or a
/// caption file read while it stands still). Nothing with subtitles off.
class OfflineCaptionLayer extends StatelessWidget {
  const OfflineCaptionLayer({
    super.key,
    required this.subtitlesOn,
    required this.player,
    required this.background,
    required this.fit,
    required this.controlsVisible,
  });

  /// How the page draws the picture, so the caption sits inside it.
  final BoxFit fit;

  /// The caption moves up over the control bar while it shows.
  final bool controlsVisible;

  final bool subtitlesOn;

  /// The page's [VideoPlayerController].
  final ValueListenable<VideoPlayerValue> player;

  /// See [offlineCaptionBackground].
  final bool background;

  @override
  Widget build(BuildContext context) {
    if (!subtitlesOn) return const SizedBox.shrink();
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: player,
      builder: (context, value, _) => value.caption.text.isEmpty
          ? const SizedBox.shrink()
          : PlacedCaption(
              video: value.size,
              fit: fit,
              controlsVisible: controlsVisible,
              child: OfflineCaption(
                  text: value.caption.text, background: background),
            ),
    );
  }
}

/// The line of dialogue over a downloaded episode, drawn as the streaming
/// player draws its captions. This page has no caption settings of its own:
/// [background] is what the viewer chose there, and the size is fixed.
class OfflineCaption extends StatelessWidget {
  const OfflineCaption(
      {super.key, required this.text, required this.background});

  /// Empty between two lines: nothing is drawn, not an empty box.
  final String text;
  final bool background;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    // Placed by [PlacedCaption] in [OfflineCaptionLayer].
    return PlayerCaptionText(text, fontSize: 18, background: background);
  }
}
