/// Which of an episode's servers the offline downloader can use, and what to
/// say when there is none.
///
/// Pure Dart (test/download_embed_test.dart). Asked BEFORE the download ad:
/// a free viewer used to watch the video first and only then learn that the
/// episode had nothing to download.
library;

import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

/// Whether the watch page can download from [server]: a fireplayer embed in
/// the Hindi catalogue, a server with a direct stream in Sub/Dub ([anikoto]).
/// Each catalogue by its own rule only.
bool serverDownloadable(Server server, {required bool anikoto}) => anikoto
    ? anikotoServerDownloadable(server)
    : fireplayerVideoId(server.serverId) != null;

/// The embed to download [info]'s episode from, or null when none of its
/// servers is one the downloader understands (only fireplayer embeds are).
///
/// Searched sub, then dub, then raw: the order the offline player's drawer
/// has always used.
String? downloadableEmbed(EpisodeInfo info) {
  for (final server in [
    ...info.subServers,
    ...info.dubServers,
    ...info.rawServers,
  ]) {
    if (fireplayerVideoId(server.serverId) != null) return server.serverId;
  }
  return null;
}

/// What to tell a viewer whose episode has no server to download from.
///
/// The backend's own reason comes first: "check your connection" is wrong
/// advice for a video the host has not got, and it used to be the only thing
/// said -- after the ad. Same precedence as the player's failure panel
/// (`failureForEpisodeInfo`).
String noDownloadMessage(EpisodeInfo info) {
  if (info.videoMissing) {
    return 'This episode has no video on the host yet. It can be downloaded '
        'once it is uploaded.';
  }
  if (info.hostsDown) {
    return 'The video host is down right now. Try the download again in a few '
        'minutes.';
  }
  final hasServers = info.subServers.isNotEmpty ||
      info.dubServers.isNotEmpty ||
      info.rawServers.isNotEmpty;
  if (hasServers) return "This episode can't be downloaded from its servers.";
  // Our API replied and had nothing: the viewer's connection carried that
  // reply, so it is not the thing to check (PlayerFailure.serverFault).
  if (info.serverAnswered) {
    return 'This episode is not available right now. The problem is on our '
        'side. Try the download again later.';
  }
  return 'Could not reach the server. Check your connection.';
}
