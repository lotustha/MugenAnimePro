/// The picture that goes with a [PlayerFailure] in a notice.
///
/// Apart from player_failure.dart, which stays free of Flutter. The notice
/// drew "no wifi" for every reason except a missing video, so a host outage
/// and an error from our own API both looked like the viewer's network
/// (test/player_failure_test.dart).
library;

import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/player_failure.dart';

IconData playerFailureIcon(PlayerFailure failure) {
  switch (failure) {
    // The only one where the viewer's own connection is the suspect.
    case PlayerFailure.noSource:
      return Icons.wifi_off_rounded;
    case PlayerFailure.videoMissing:
      return Icons.videocam_off_rounded;
    // Somebody else's machine: our API, or the video host.
    case PlayerFailure.serverFault:
    case PlayerFailure.hostsDown:
    case PlayerFailure.allServersFailed:
      return Icons.cloud_off_rounded;
    case PlayerFailure.rendererCrashed:
      return Icons.refresh_rounded;
  }
}
