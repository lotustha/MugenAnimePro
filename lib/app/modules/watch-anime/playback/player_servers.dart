import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

/// One server the native player's sheet can switch to.
class PlayerServerChoice {
  const PlayerServerChoice(this.server, this.label, {this.group = ''});

  final Server server;

  /// `Sub HD-1`, `Server 2 Hindi`: the same text as the page's server chips
  /// ([serverChipLabel]).
  final String label;

  /// The list the server came in: `Sub`, `Dub` or `Raw`. What a caller sorts
  /// or groups on -- the label does not always start with it.
  final String group;
}

/// The episode's servers, sub then dub then raw.
List<PlayerServerChoice> playerServerChoices(EpisodeInfo info) => [
      for (final s in info.subServers) _choice(s, 'Sub'),
      for (final s in info.dubServers) _choice(s, 'Dub'),
      for (final s in info.rawServers) _choice(s, 'Raw'),
    ];

PlayerServerChoice _choice(Server server, String group) =>
    PlayerServerChoice(server, serverChipLabel(server, group), group: group);

/// [all] with the group of the server that is playing ([selectedId], a
/// server's `id`) moved to the front, the order otherwise kept.
///
/// For a row that scrolls: the audio being played comes first, so the server
/// in use is in view. By [PlayerServerChoice.group], never by the label's
/// first word: "Server 2 Hindi" and "Dub Server 1" are one group.
List<PlayerServerChoice> playingGroupFirst(
    List<PlayerServerChoice> all, String? selectedId) {
  String? playing;
  for (final c in all) {
    if (c.server.id == selectedId) {
      playing = c.group;
      break;
    }
  }
  if (playing == null) return all;
  return [
    ...all.where((c) => c.group == playing),
    ...all.where((c) => c.group != playing),
  ];
}
