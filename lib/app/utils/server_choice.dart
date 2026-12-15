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
