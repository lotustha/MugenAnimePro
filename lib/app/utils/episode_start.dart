/// The order of the steps that start an episode.
///
/// Free of GetX, the webview and the ad SDK (test/episode_start_test.dart):
/// the controller supplies what each step DOES, this file owns the ORDER --
/// which is the part that went wrong.
///
/// 2026-12-13: the unlock gate ran before the app had asked whether the
/// episode had anything to play. A free viewer watched a rewarded video and
/// was then told "Episode unavailable"; the episode was written to their
/// watched list on the way; and the player was left pointing at the previous
/// episode's source. So:
///
///   * a viewer who owes an ad gets the servers fetched FIRST, and is asked
///     for the ad only when there is something to play;
///   * nothing is marked watched until the gate has passed AND a server
///     exists ([play] is the only step allowed to record it);
///   * the servers are fetched exactly once per start, whichever side of the
///     gate that lands on.
library;

import 'dart:async';

import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

enum EpisodeStartOutcome {
  /// A server was chosen and handed to the player.
  playing,

  /// The episode is on screen with nothing to play; the reason is showing.
  unavailable,

  /// The viewer turned the unlock down. Nothing on screen changed.
  declined,

  /// The page closed, or moved to another episode, while this was in flight.
  abandoned,
}

/// Runs one episode start, in order.
///
/// * [needsUnlock] is the gate's own answer (`EpisodeGate.prompt`, from
///   `episodeGateFor` in up_next_offer.dart): the rule for WHO is asked is
///   not this file's, only when.
/// * [fetchServers] asks the catalogue for the episode's servers. Called once.
/// * [unlock] is the rewarded-ad gate; true once the episode may play. Only
///   called when [needsUnlock] and the episode has a server.
/// * [showEpisode] moves the page to the episode: the previous player (web or
///   native) is torn down here and the row is highlighted. Runs before the
///   fetch for a viewer who owes nothing, exactly as it always did -- they get
///   the spinner at once rather than a dead tap.
/// * [pageOpen] is false once the page has been closed.
/// * [stillShowing] is false once the page has moved on from the episode that
///   [showEpisode] put up.
/// * [play] marks the episode watched and starts the chosen server. It is
///   also the only step that tells a watch-party room the host has moved.
/// * [fail] puts up the unavailable state for an episode with no server. It
///   is always preceded by [showEpisode], so the previous episode is never
///   what is left on screen under the new one's name.
Future<EpisodeStartOutcome> runEpisodeStart({
  required bool needsUnlock,
  required Future<EpisodeInfo> Function() fetchServers,
  required Future<bool> Function() unlock,
  required FutureOr<void> Function() showEpisode,
  required bool Function() pageOpen,
  required bool Function() stillShowing,
  required FutureOr<void> Function(EpisodeInfo info) play,
  required FutureOr<void> Function(EpisodeInfo info) fail,
}) async {
  EpisodeInfo? info;

  if (needsUnlock) {
    info = await fetchServers();
    if (!pageOpen()) return EpisodeStartOutcome.abandoned;
    // Nothing to play: no ad for nothing. Falls through to show the episode
    // and say why.
    if (hasPlayableServer(info)) {
      if (!await unlock()) return EpisodeStartOutcome.declined;
      // The gate is a dialog, a rewarded video and possibly the VIP page.
      if (!pageOpen()) return EpisodeStartOutcome.abandoned;
    }
  }

  await showEpisode();

  info ??= await fetchServers();
  // The viewer left, or moved to another episode, while this one was being
  // fetched: its answer must not land on whatever is on screen now.
  if (!pageOpen() || !stillShowing()) return EpisodeStartOutcome.abandoned;

  if (!hasPlayableServer(info)) {
    await fail(info);
    return EpisodeStartOutcome.unavailable;
  }

  await play(info);
  return EpisodeStartOutcome.playing;
}
