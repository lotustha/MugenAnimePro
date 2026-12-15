import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart'
    show nextPollDelay;

/// What a following member should do after one poll, given the host's state.
enum FollowKind { none, switchEpisode, seek, pause, play, episodeOnly }

/// One follow decision. [episodePath] is set for [FollowKind.switchEpisode],
/// [seconds] for [FollowKind.seek]; everything else carries no payload.
class FollowAction {
  final FollowKind kind;
  final String? episodePath;
  final int? seconds;

  const FollowAction._(this.kind, {this.episodePath, this.seconds});

  static const none = FollowAction._(FollowKind.none);
  static const pause = FollowAction._(FollowKind.pause);
  static const play = FollowAction._(FollowKind.play);
  static const episodeOnly = FollowAction._(FollowKind.episodeOnly);

  const FollowAction.switchEpisode(String path)
      : this._(FollowKind.switchEpisode, episodePath: path);

  const FollowAction.seek(int s) : this._(FollowKind.seek, seconds: s);

  @override
  String toString() => 'FollowAction($kind'
      '${episodePath != null ? ', $episodePath' : ''}'
      '${seconds != null ? ', ${seconds}s' : ''})';
}

/// Members never seek for drift under this: two polls of jitter would
/// otherwise turn into a seek war between the host's report and the
/// member's player.
const int kFollowDeadBandSeconds = 6;

/// A member who paused on purpose keeps that pause this long before the
/// host's "playing" wins again.
const Duration kUserPauseGrace = Duration(seconds: 10);

/// One decision per poll. Order matters: mode, episode, seekability,
/// pause state, then time. Pure — see party_follow_policy_test.dart.
///
/// The seek target is the host's reported playhead advanced by how long ago
/// they reported it ([HostState.ageSeconds]) — unless the host is paused, in
/// which case their playhead has not moved since.
FollowAction decideFollow({
  required HostState host,
  required String myEpisodePath,
  required int? myPlayhead,
  required bool myPaused,
  required bool canSeek,
  required bool following,
  DateTime? userPausedAt,
  required DateTime now,
}) {
  if (!following) return FollowAction.none;
  if (host.episodePath.isNotEmpty && host.episodePath != myEpisodePath) {
    return FollowAction.switchEpisode(host.episodePath);
  }
  if (!canSeek) return FollowAction.episodeOnly;
  final hostAt = host.playheadSeconds;
  if (hostAt == null || myPlayhead == null) return FollowAction.none;
  if (host.paused && !myPaused) return FollowAction.pause;
  if (!host.paused && myPaused) {
    final recent =
        userPausedAt != null && now.difference(userPausedAt) < kUserPauseGrace;
    return recent ? FollowAction.none : FollowAction.play;
  }
  final target = hostAt + (host.paused ? 0 : (host.ageSeconds ?? 0));
  if ((myPlayhead - target).abs() > kFollowDeadBandSeconds) {
    return FollowAction.seek(target);
  }
  return FollowAction.none;
}

/// Hosts and followers exchange time every 5 s; everyone else keeps the
/// room's cadence ([nextPollDelay]).
Duration partyPollDelay({required bool fcmHealthy, required bool syncing}) =>
    syncing
        ? const Duration(seconds: 5)
        : nextPollDelay(fcmHealthy: fcmHealthy);

/// Spec 5.5: a seek/pause/play that throws (embed swapped mid-call) is
/// logged and simply retried next poll, but a failed episode switch (the
/// detail fetch failed) drops the member to Free watch -- retrying it every
/// 5 s would hammer the fetch and never tell the viewer.
bool followFailureEndsFollowing(FollowKind kind) =>
    kind == FollowKind.switchEpisode;
