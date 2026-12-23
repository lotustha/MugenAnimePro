/// The wakelock is one shared flag, held for two different reasons: a video
/// on screen, and an HLS download in flight. DownloadService already refuses
/// to release it while a player route is open (`_updateWakelock`); this is
/// the mirror rule for the players, so closing one mid-download doesn't cut
/// the download's wakelock out from under it.
bool shouldReleaseWakelockOnPlayerClose({required bool downloadActive}) =>
    !downloadActive;

/// The same flag, given up by something that is not a player: a rewarded ad
/// when it closes. It may not take it from a player page that is open. The
/// unlock ad is shown over the watch page, which asks for the lock once, when
/// it opens: switching it off there left the episode that followed free to
/// dim and sleep.
///
/// [playerOpen] is DownloadService's own answer for the page on top
/// (`routeHoldsPlaybackWakelock`), or a watch page still open under another
/// page.
bool shouldReleaseWakelockAfterAd({required bool playerOpen}) => !playerOpen;
