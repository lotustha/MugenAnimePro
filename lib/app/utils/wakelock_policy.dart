/// The wakelock is one shared flag, held for two different reasons: a video
/// on screen, and an HLS download in flight. DownloadService already refuses
/// to release it while a player route is open (`_updateWakelock`); this is
/// the mirror rule for the players, so closing one mid-download doesn't cut
/// the download's wakelock out from under it.
bool shouldReleaseWakelockOnPlayerClose({required bool downloadActive}) =>
    !downloadActive;
