import 'package:suraj_anime/app/model/episode_info.dart';

/// Which server an episode should play on.
///
/// Pure, because the rule is small and the cases that matter are miserable to
/// reach by hand: a stored choice for a server the provider has since dropped,
/// and a choice stored by a build whose ids were shaped differently.
///
/// The rule:
///   * nobody has chosen -> the first **sub** server;
///   * the viewer has chosen -> their server, for as long as it is offered;
///   * their server is gone -> back to the default.

/// The server to play when the viewer has expressed no preference.
///
/// Sub first, deliberately. Anikoto never returns raw servers so this was
/// already the effective answer there, but the Hindi catalogue does populate
/// them and used to take raw ahead of sub. Dub and raw remain as fallbacks so
/// an episode that has no sub still plays rather than showing a dead player.
Server? defaultServer(EpisodeInfo info) {
  for (final group in [info.subServers, info.dubServers, info.rawServers]) {
    if (group.isNotEmpty) return group.first;
  }
  return null;
}

/// Whether [info] offers anything a player can be pointed at.
///
/// Asked of the servers, not of [EpisodeInfo.status]: this is what decides
/// whether a free viewer is shown an ad to unlock the episode, and a status
/// flag with an empty list behind it is still nothing to play.
bool hasPlayableServer(EpisodeInfo info) {
  for (final group in [info.subServers, info.dubServers, info.rawServers]) {
    for (final server in group) {
      if (server.serverId.isNotEmpty) return true;
    }
  }
  return false;
}

/// The server to play given the viewer's [saved] choice, if any.
///
/// A saved choice that is no longer offered falls back to [defaultServer] --
/// not to another server in the same group. If the provider dropped the exact
/// server someone picked, the next one along in that group is no more likely
/// to be what they wanted than the default is, and the default is at least
/// the one the app is confident in.
Server? chooseServer(EpisodeInfo info, Server? saved) {
  if (saved == null) return defaultServer(info);

  final offered = [...info.subServers, ...info.dubServers, ...info.rawServers];

  for (final s in offered) {
    if (s.id == saved.id) return s;
  }
  // Ids used to be the bare label, shared between the sub and dub groups.
  // Type plus label is what those older rows really identify, so honour them
  // rather than silently resetting every install that had a preference.
  for (final s in offered) {
    if (s.type == saved.type && s.label == saved.label) return s;
  }

  return defaultServer(info);
}

// ── Audio: Sub or Dub ───────────────────────────────────────────────────────
//
// A Sub/Dub episode's audio is chosen by its server group, not by a track in
// the stream: each stream carries one language. Picking "Dub" therefore means
// moving to a dub server. These keep that a clear, named choice instead of a
// server label the viewer has to know to look for.

/// The two audio languages a Sub/Dub episode can offer.
enum SubDubAudio {
  sub('Japanese', 'SUB'),
  dub('English', 'DUB');

  const SubDubAudio(this.label, this.tag);

  /// The language, for the switch (`Japanese`).
  final String label;

  /// The short tag beside it (`SUB`).
  final String tag;
}

/// Whether the episode has both a sub and a dub server. Not asked of
/// `serverId`: a Sub/Dub server's stream is looked up when it is picked, so
/// the id is often still empty here, as it is for the server chips.
bool offersSubAndDub(EpisodeInfo info) =>
    info.subServers.isNotEmpty && info.dubServers.isNotEmpty;

/// Which audio [server] plays; null for a raw server or one not offered.
SubDubAudio? audioOf(EpisodeInfo info, Server server) {
  if (info.subServers.any((s) => s.id == server.id)) return SubDubAudio.sub;
  if (info.dubServers.any((s) => s.id == server.id)) return SubDubAudio.dub;
  return null;
}

/// The server to play for [want]: the one with [current]'s name when that
/// side has it (HD-2 sub -> HD-2 dub), else the first; never one in [dead]
/// (`serverId`s already failed for this episode). Null when none is left.
Server? serverForAudio(
  EpisodeInfo info,
  SubDubAudio want, {
  Server? current,
  Set<String> dead = const {},
}) {
  final group = want == SubDubAudio.sub ? info.subServers : info.dubServers;
  bool usable(Server s) =>
      s.serverId.isEmpty || !dead.contains(s.serverId);
  if (current != null) {
    for (final s in group) {
      if (s.label == current.label && usable(s)) return s;
    }
  }
  for (final s in group) {
    if (usable(s)) return s;
  }
  return null;
}
