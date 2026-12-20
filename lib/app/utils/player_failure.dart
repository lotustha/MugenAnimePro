/// Why the player area is showing a message instead of a video, and what it
/// says about it.
///
/// Pure Dart on purpose (test/player_failure_test.dart): the controller decides
/// WHEN the player has failed; what the viewer is told lives here.
///
/// 2026-12-13: an episode the host had not uploaded yet answered with no
/// servers and `videoMissing: true`. The app showed the renderer-crash panel
/// ("The player ran out of memory. Reload, or try another server.") over the
/// PREVIOUS episode's source, so the reload button and the server chips both
/// started the previous episode under the new episode's name -- and the notice
/// blamed the viewer's connection for a video that did not exist.
library;

import 'package:suraj_anime/app/model/episode_info.dart';

enum PlayerFailure {
  /// Android killed the webview's renderer and the silent reloads ran out.
  rendererCrashed,

  /// Every server for this episode was tried and none loaded.
  allServersFailed,

  /// No servers came back and nothing says why, because nothing answered:
  /// no signal, a timeout, or a page that was not ours.
  noSource,

  /// Our own API answered and had no servers and no reason to give: an error
  /// body, an error status, or a catalogue (anikoto) with nothing listed. The
  /// viewer's connection carried that answer, so it is not the thing to check.
  serverFault,

  /// No servers came back because their host is failing right now.
  hostsDown,

  /// The host answered, and it has no video for this episode.
  videoMissing,
}

/// What the player panel says for a [PlayerFailure], and what its button does.
class PlayerFailureCopy {
  final String message;
  final String action;

  /// True: the button rebuilds the webview on the same server (a renderer
  /// crash -- the source is fine, the process died). False: it asks for this
  /// episode's servers again, because there is nothing loaded to rebuild.
  final bool reloadsPlayer;

  const PlayerFailureCopy(this.message, this.action,
      {this.reloadsPlayer = false});
}

PlayerFailureCopy playerFailureCopy(PlayerFailure failure) {
  switch (failure) {
    case PlayerFailure.rendererCrashed:
      return const PlayerFailureCopy(
        'The player ran out of memory. Reload, or try another server.',
        'Reload player',
        reloadsPlayer: true,
      );
    case PlayerFailure.allServersFailed:
      return const PlayerFailureCopy(
        'No server could load this episode. Try another episode, or check '
            'back later.',
        'Try again',
      );
    case PlayerFailure.noSource:
      return const PlayerFailureCopy(
        'We could not load a player for this episode. Check your connection '
            'and try again.',
        'Try again',
      );
    case PlayerFailure.serverFault:
      return const PlayerFailureCopy(
        'This episode is not available right now. The problem is on our '
            'side. Try again later, or pick another episode.',
        'Try again',
      );
    case PlayerFailure.hostsDown:
      return const PlayerFailureCopy(
        'The video host is down right now. It usually comes back within a '
            'few minutes.',
        'Try again',
      );
    case PlayerFailure.videoMissing:
      return const PlayerFailureCopy(
        'This episode has no video on the host yet. It will play here once '
            'it is uploaded.',
        'Check again',
      );
  }
}

/// The reason to show when an episode came back with nothing to play.
///
/// [EpisodeInfo.videoMissing] outranks [EpisodeInfo.hostsDown]: "there is no
/// file" is the more specific answer, and retrying in a few minutes -- what
/// the hosts-down copy suggests -- would not help it.
///
/// With no reason given, [EpisodeInfo.serverAnswered] decides who is asked to
/// do something: the viewer (their connection) only when nothing answered.
PlayerFailure failureForEpisodeInfo(EpisodeInfo info) {
  if (info.videoMissing) return PlayerFailure.videoMissing;
  if (info.hostsDown) return PlayerFailure.hostsDown;
  if (info.serverAnswered) return PlayerFailure.serverFault;
  return PlayerFailure.noSource;
}

/// What the player area is showing.
enum PlayerArea {
  /// The spinner: an episode or a server is being started.
  loading,

  /// The failure panel, with its reason.
  failed,

  /// "Select an episode": nothing has been asked to play.
  empty,

  /// The player: the native one when it holds the episode, the webview
  /// otherwise.
  video,
}

/// Decides what the player area shows. One rule for the view that draws it
/// and the controller that asks whether a video is up.
///
/// The order is the point. A failure is tested BEFORE the source: an episode
/// whose servers never arrived has no source of its own, and when the source
/// was looked at first the answer came from whatever the previous episode had
/// left there.
///
/// [nativeOnScreen]: the native player holds this episode. [failed] is the
/// web player's word about itself (a dead renderer, a host that would not
/// load), so it does not take a native player off the screen -- it never
/// did. A native player with no source behind it is not a video, though: the
/// source is published before any player is chosen, so that combination only
/// means the episode has been torn down.
PlayerArea playerAreaFor({
  required bool loading,
  required bool failed,
  required bool nativeOnScreen,
  required String? link,
}) {
  if (loading) return PlayerArea.loading;
  final hasLink = link != null && link.isNotEmpty && link != 'error';
  if (nativeOnScreen && hasLink) return PlayerArea.video;
  if (failed) return PlayerArea.failed;
  return hasLink ? PlayerArea.video : PlayerArea.empty;
}
