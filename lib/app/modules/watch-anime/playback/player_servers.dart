import 'package:suraj_anime/app/model/episode_info.dart';

/// One server the native player's sheet can switch to.
class PlayerServerChoice {
  const PlayerServerChoice(this.server, this.label);

  final Server server;

  /// `Sub HD-1`: the same text as the page's server chips.
  final String label;
}

/// The episode's servers, sub then dub then raw.
List<PlayerServerChoice> playerServerChoices(EpisodeInfo info) => [
      for (final s in info.subServers) PlayerServerChoice(s, 'Sub ${s.label}'),
      for (final s in info.dubServers) PlayerServerChoice(s, 'Dub ${s.label}'),
      for (final s in info.rawServers) PlayerServerChoice(s, 'Raw ${s.label}'),
    ];
