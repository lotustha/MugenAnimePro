import 'package:flutter/foundation.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

import 'player_servers.dart';

/// What the watch page hands the native player's overlay: the title and
/// episode line for the top bar, and the page-level actions (back,
/// fullscreen, switching to the web player, servers, next episode) the
/// overlay's buttons call.
class NativePlayerHostUi {
  const NativePlayerHostUi({
    required this.title,
    this.episodeLine,
    required this.onBack,
    required this.fullscreen,
    required this.onToggleFullscreen,
    this.onSwitchToWeb,
    this.servers = const [],
    this.selectedServerId,
    this.onSelectServer,
    this.serverNote,
    this.audio,
    this.onSelectAudio,
    this.onNextEpisode,
    this.onPreviousEpisode,
    this.onCast,
  });

  /// The anime's title, first line of the top bar.
  final String title;

  /// `E1 · Nora Inu "G"` under the title; none when null.
  final String? episodeLine;

  /// The top bar's Back. The page passes `Navigator.maybePop` so a watch
  /// party's leave confirm still runs.
  final VoidCallback onBack;

  /// Whether the player fills the screen (drives the Fullscreen button and
  /// the SafeArea).
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  /// `Switch to web player` for the rest of this episode: a button at the
  /// end of the top bar. Null hides it.
  final VoidCallback? onSwitchToWeb;

  /// The episode's servers for the settings sheet, and the one playing.
  final List<PlayerServerChoice> servers;

  /// The playing server's `id`.
  final String? selectedServerId;
  final void Function(Server server)? onSelectServer;

  /// One line under the server rows, from the page: what it has to say about
  /// this episode's servers as a whole (`No Hindi audio for this episode
  /// right now`). Null for no line.
  final String? serverNote;

  /// Sub or Dub, for an episode that has both: the language the playing
  /// server gives, and the switch to the other group. A null [onSelectAudio]
  /// means there is no such choice (one group only, or Hindi).
  final SubDubAudio? audio;
  final void Function(SubDubAudio audio)? onSelectAudio;

  /// Plays what follows this episode through the page's up-next path (the
  /// same unlock rules as the up-next card). Null when nothing follows: no
  /// `Next ep` button and no countdown.
  final VoidCallback? onNextEpisode;

  /// Plays the episode before this one: a `Prev ep` button beside
  /// `Next ep` (Kiro's player had it in the old ⋮ menu). Null hides it.
  final VoidCallback? onPreviousEpisode;

  /// Opens the cast device picker; null while no cast device is around.
  final VoidCallback? onCast;
}

/// `E1 · Nora Inu "G"`; just `E5` when the title is empty or only repeats
/// the number (`Episode 5`, `5`); null without an episode or its number.
String? formatEpisodeLine(Episode? e) {
  final order = e?.order;
  if (e == null || order == null) return null;
  final title = (e.title ?? '').trim();
  final redundant = title.isEmpty ||
      title == '$order' ||
      title.toLowerCase() == 'episode $order';
  return redundant ? 'E$order' : 'E$order · $title';
}
