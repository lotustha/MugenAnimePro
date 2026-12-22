import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/model/watch_party.dart';

const String kInviteCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Normalizes and validates an invite code.
///
/// - Trims and uppercases the input
/// - Returns null if not exactly 6 characters after normalization
/// - Returns null if any character is not in [kInviteCodeAlphabet]
/// - Does NOT forgivingly map excluded glyphs (0/O/1/I are intentionally excluded)
String? normalizeInviteCode(String raw) {
  final normalized = raw.trim().toUpperCase();

  if (normalized.length != 6) {
    return null;
  }

  if (!normalized
      .split('')
      .every((char) => kInviteCodeAlphabet.contains(char))) {
    return null;
  }

  return normalized;
}

/// Cooldown between two chat messages, in milliseconds.
///
/// Shared by [canSendMessage]/[sendCooldownRemainingMs] and the room UI's
/// send-button cooldown ring, so the rule enforced here and the ring drawn
/// on screen cannot drift apart.
const int kSendCooldownMs = 2000;

/// The chat composer's hard cap, mirrored from the server's own limit.
const int kPartyMessageMaxLength = 500;

/// Determines whether a message can be sent based on cooldown rules.
///
/// Returns true when [lastSentMs] is null (first message) or when
/// at least [kSendCooldownMs] have elapsed since [lastSentMs].
bool canSendMessage({
  required int nowMs,
  required int? lastSentMs,
}) {
  if (lastSentMs == null) {
    return true;
  }

  return nowMs - lastSentMs >= kSendCooldownMs;
}

/// Calculates remaining cooldown time in milliseconds.
///
/// Returns 0 when a message can be sent (either [lastSentMs] is null
/// or cooldown has elapsed). Otherwise returns the milliseconds remaining.
int sendCooldownRemainingMs({
  required int nowMs,
  required int? lastSentMs,
}) {
  if (lastSentMs == null) {
    return 0;
  }

  final elapsed = nowMs - lastSentMs;
  if (elapsed >= kSendCooldownMs) {
    return 0;
  }

  return kSendCooldownMs - elapsed;
}

/// Maps a raw `WatchPartyException.message` down to what a viewer should
/// read.
///
/// The server passes a handful of moderation/lifecycle states through as a
/// single bare word ('banned', 'full', 'ended') rather than a sentence —
/// this is where they become one. Every other message (validation text, the
/// literal 429 rate-limit string 'slow down', a network failure) is already
/// human-facing and is returned unchanged.
String friendlyPartyErrorMessage(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'banned':
      return 'The host removed you from this party';
    case 'full':
      return 'This party is full';
    case 'ended':
      return 'This party has ended';
    default:
      return raw;
  }
}

/// Whether [uid] is [party]'s host -- the one identity check every
/// host-only branch shares (`WatchPartyController.isHost`, the join gate's
/// host bypass, the route choice in `openWatchParty`), so they cannot drift.
///
/// An empty or null [uid] is never a host, and a party whose `hostUid` is
/// blank (the controller's placeholder before the room loads) has no host
/// at all -- so signed-out and not-yet-loaded both read as "not the host"
/// rather than matching '' == ''.
bool partyHostedBy(WatchParty party, String? uid) =>
    uid != null && uid.isNotEmpty && uid == party.hostUid;

/// Party-list ordering for the home strip and the View-all page: the rooms
/// with the most people in them first, a VIP host breaking ties. Returns a
/// new list; the input is left untouched.
List<WatchParty> sortPartiesByViewers(Iterable<WatchParty> parties) {
  final out = parties.toList();
  out.sort((a, b) {
    final byViewers = b.memberCount.compareTo(a.memberCount);
    if (byViewers != 0) return byViewers;
    if (a.hostIsVip != b.hostIsVip) return a.hostIsVip ? -1 : 1;
    return a.id.compareTo(b.id);
  });
  return out;
}

/// Whether a viewer who is turned away from a room (its title is closed on
/// their phone) is also taken out of it on the server. A member is. A host
/// never: a host's leave ends the room for everybody in it.
bool turnedAwayLeavesParty({required bool isHost}) => !isHost;

/// The rooms this viewer is shown: [parties] without those on a title that
/// is closed to them ([locked], by the room's `detailUrl`). The same order.
List<WatchParty> partiesOpenTo(
  Iterable<WatchParty> parties, {
  required bool Function(String detailUrl) locked,
}) =>
    [
      for (final party in parties)
        if (!locked(party.detailUrl)) party,
    ];

/// The strip shows only rooms anyone can walk into; private rooms are
/// listed on the View-all page (badged) and need their invite code.
List<WatchParty> publicParties(Iterable<WatchParty> parties) =>
    sortPartiesByViewers(parties.where((p) => !p.isPrivate));

/// Case-insensitive substring search over party title, anime title and host
/// name. A blank query returns the input unchanged (same order), so the
/// caller can hand it an already viewer-sorted list.
List<WatchParty> filterParties(Iterable<WatchParty> parties, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return parties.toList();
  return parties
      .where((p) =>
          p.title.toLowerCase().contains(q) ||
          p.animeTitle.toLowerCase().contains(q) ||
          p.hostName.toLowerCase().contains(q))
      .toList();
}

/// "Ep 12" for a party on an episode — "S2 · Ep 3" when it's not season 1 —
/// or null when the party's path names no episode (a movie, a series page,
/// a legacy row), in which case the UI shows nothing rather than "Ep 0".
String? partyEpisodeLabel(WatchParty party) {
  final ref = episodeRefFromTargetId(party.episodePath);
  if (ref == null) return null;
  final season = int.tryParse(ref.season);
  final ep = 'Ep ${ref.episode}';
  return (season == null || season == 1) ? ep : 'S$season · $ep';
}

/// Spec 2.2/5.5: Following is the default on join *and on every host
/// episode switch* -- a member in Free watch (by choice, or dropped there by
/// a failed switch) rejoins the host's episode the next time the host moves
/// the room. True exactly when a member who is not following sees the host's
/// path change between two host reports. The first report ([previousHostPath]
/// null) is not a switch, an empty path (legacy row) is not one either, and
/// the host is never in follow mode.
bool shouldResumeFollowing({
  required String? previousHostPath,
  required String hostPath,
  required bool following,
  required bool isHost,
}) {
  if (isHost || following) return false;
  if (previousHostPath == null || hostPath.isEmpty) return false;
  return previousHostPath != hostPath;
}

/// The `episodePath` a host poll should carry. A queued switch ([pending],
/// from `notifyHostEpisode`) always goes out. Otherwise the host's episode
/// ([current]: the last one that actually played on their page, not merely
/// the row that is lit) rides along -- unless it is the one the server's VIP
/// gate already [refused]: sending it again would 403 every 5 s, and because
/// the server refuses before it writes the heartbeat and host state, the room
/// would look "reconnecting" and followers would get no host time. Omitting
/// it lets the plain host poll succeed until the path actually changes.
String? hostPollEpisodePath({
  required String? pending,
  required String? current,
  required String? refused,
}) {
  if (pending != null && pending.isNotEmpty) return pending;
  if (current == null || current.isEmpty) return null;
  return current == refused ? null : current;
}

/// The playhead a poll should carry.
///
/// A member's is always their own. A host's is the room's clock, and it only
/// means something for the episode the room is on: [publishedPath], the last
/// one that actually started on the host's player. While the host is looking
/// at another episode -- one still loading its servers, or one that turned
/// out to have no video -- their player sits at 0:00, and reporting that
/// would seek every follower back to the start of the episode they are still
/// watching. Null is "no report": without a host time the follow policy
/// leaves a member where they are (decideFollow).
int? partyPollPlayhead({
  required bool isHost,
  required String? onScreenPath,
  required String? publishedPath,
  required int? playhead,
}) {
  if (!isHost) return playhead;
  if (onScreenPath == null || onScreenPath != publishedPath) return null;
  return playhead;
}

/// Whether a poll's follow decision must be dropped instead of dispatched.
///
/// Three reasons: there is no player to drive, the viewer is the host (hosts
/// follow nobody), or an episode switch is still loading. That last one is
/// the important case: a switch takes seconds, the poll tick is 5s, and a
/// second decision computed while the old player is still on screen would
/// order the same switch again -- or seek a player that is being replaced.
bool shouldSkipFollowDispatch({
  required bool hasTarget,
  required bool isHost,
  required bool switchInFlight,
}) =>
    !hasTarget || isHost || switchInFlight;

/// Whether the party's join pass stands in for the per-episode unlock ad.
///
/// Only while the party is actually mounted on this page, only when this
/// install holds the party's pass, and only for the episode the party is on
/// (the host's current report, falling back to the party row) -- browsing to
/// any other episode pays the normal gate. Two blank paths never match: a
/// legacy party row with no episodePath must not unlock whatever episode a
/// half-initialised page asks about.
bool partyPassCoversEpisode({
  required bool partyMounted,
  required bool hasPass,
  required String episodePath,
  required String partyEpisodePath,
}) =>
    partyMounted &&
    hasPass &&
    episodePath.isNotEmpty &&
    episodePath == partyEpisodePath;

/// Whether a tap reaching `getEpisodeInfo` while a party is mounted is
/// exempt from the party episode gate (the VIP-host lock / the member
/// "stop following?" confirm). Spec 2.1 locks *switching to another
/// episode*, so everything that is not a switch passes:
///
/// - the follow engine executing the host's own move ([followSwitching]);
/// - the page's FIRST episode ([hasCurrentEpisode] false) -- the initial
///   autoplay of a host re-entering their party or a member's deep link:
///   nothing is playing yet, so nothing is being switched away from, and
///   gating it left a free host permanently unable to start playback;
/// - a re-tap of the episode already playing ([sameAsCurrent], judged
///   path-first by the caller via `sameStoredEpisode`);
/// - the party's own episode ([tappedPath] == [partyEpisodePath], the
///   host's latest report falling back to the party row) -- opening the
///   episode the room is on is never a switch, whoever taps it.
///
/// Two blank paths never match, the same rule as [partyPassCoversEpisode].
bool partyEpisodeGateExempt({
  required bool followSwitching,
  required bool hasCurrentEpisode,
  required bool sameAsCurrent,
  required String tappedPath,
  required String partyEpisodePath,
}) {
  if (followSwitching || !hasCurrentEpisode || sameAsCurrent) return true;
  return tappedPath.isNotEmpty && tappedPath == partyEpisodePath;
}

/// Spec 2.1: moving a live room to another episode is a VIP perk. Plain
/// hosts keep hosting the episode the party started on; members are never
/// "switching the room" at all (their own taps drop them to Free watch
/// instead -- see the confirm in WatchAnimeController.getEpisodeInfo).
bool hostMaySwitchEpisode({required bool isHost, required bool isVip}) =>
    isHost && isVip;

/// The mode chip's label (spec 6.3). Free watch wins outright: episodeOnly
/// is a *constraint on following* (the embed cannot seek), so it reads as a
/// suffix of "Following host" and never as a state of its own.
String partyModeLabel({required bool following, required bool episodeOnly}) {
  if (!following) return 'Free watch';
  return episodeOnly ? 'Following host · episode only' : 'Following host';
}
