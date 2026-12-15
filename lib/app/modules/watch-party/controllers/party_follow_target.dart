/// The slice of the watch page the follow engine drives.
///
/// `WatchAnimeController` implements this; `WatchPartyController` only ever
/// talks to the player through it, so the room controller stays testable
/// with a recording fake (see watch_party_loop_test.dart) and never reaches
/// into the webview itself.
abstract class PartyFollowTarget {
  /// Site-relative path of the episode on screen, null before one loads.
  String? get currentEpisodePath;

  /// The player's current time in whole seconds, null until the bridge has
  /// reported one for the episode on screen.
  int? get playheadSeconds;

  /// Whether the player is paused right now.
  bool get paused;

  /// False for wrapped/cross-origin embeds where `seekTo`/`pause`/`play`
  /// cannot reach the video element; the policy then follows the host's
  /// episode only.
  bool get canSeek;

  /// Opens [path] in place: no navigation, the room stays mounted. The anime
  /// fields are what the host reported, so a member following into another
  /// series can still resolve the detail page.
  Future<void> openEpisodeByPath(
    String path, {
    String? animeTitle,
    String? detailUrl,
    String? posterUrl,
  });

  Future<void> seekTo(int seconds);

  Future<void> pause();

  Future<void> play();
}
