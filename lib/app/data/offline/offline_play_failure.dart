/// Why a finished download would not play in the offline player, and what
/// the viewer is told about it.
///
/// Pure (test/offline_play_failure_test.dart): the controller says which step
/// was running and hands over what was thrown; the cause and its wording are
/// decided here.
///
/// There used to be one sentence for every cause, "This download could not
/// be played. Delete it and download the episode again.", with the error
/// dropped. That told a viewer to delete a good episode when the app's own
/// local server had not started, and left nothing to read afterwards.
library;

import 'dart:async';
import 'dart:io';

import 'package:suraj_anime/app/data/offline/hls_playlists.dart';

/// How long the player gets to open a download before it is called stuck.
///
/// The stream is on this device, served over loopback, and opens in about a
/// second; without a limit a load that never reported ready or an error was
/// a spinner for good, with nothing said and nothing logged.
const offlineOpenTimeout = Duration(seconds: 20);

/// The step of opening a download that was running when it failed.
enum OfflineOpenStep {
  /// Looking for the download's files on the device.
  files,

  /// Starting the loopback server the player reads them through.
  server,

  /// The player opening the stream.
  player,
}

enum OfflinePlayFailure {
  /// A playlist or the first segment is not on the device (cleared storage, a
  /// download cut off before it was written), or its folder cannot be read.
  filesMissing,

  /// The local media server would not start. The download itself is fine.
  serverFailed,

  /// The player was given the stream and refused it: a damaged segment, or a
  /// format this device will not decode.
  playerRejected,

  /// The player neither opened the stream nor refused it in
  /// [offlineOpenTimeout].
  timedOut,

  /// It opened and played, and then the player reported an error.
  stoppedMidPlay,
}

/// Thrown by the controller when [missingOfflineFiles] finds something gone.
class OfflineFilesMissing implements Exception {
  final List<String> names;
  const OfflineFilesMissing(this.names);

  @override
  String toString() => 'OfflineFilesMissing: ${names.join(', ')}';
}

/// What the player said about an error partway through an episode. A type of
/// its own so the reports group under its name.
class OfflinePlaybackError implements Exception {
  final String description;
  const OfflinePlaybackError(this.description);

  @override
  String toString() => 'OfflinePlaybackError: $description';
}

/// The files a download cannot start without: the master playlist, the video
/// playlist it points at, and that playlist's first segment.
final offlineEssentialFiles = List<String>.unmodifiable(
    ['master.m3u8', 'video.m3u8', segmentName('v', 0)]);

/// Which of [offlineEssentialFiles] are not in [dir]. Empty when the download
/// has what it needs to start; all of them when the directory is gone.
Future<List<String>> missingOfflineFiles(Directory dir) async {
  final missing = <String>[];
  for (final name in offlineEssentialFiles) {
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    if (!await file.exists()) missing.add(name);
  }
  return missing;
}

/// The cause, from the step that was running and what it threw.
OfflinePlayFailure offlineOpenFailure(OfflineOpenStep step, Object error) {
  switch (step) {
    case OfflineOpenStep.files:
      return OfflinePlayFailure.filesMissing;
    case OfflineOpenStep.server:
      return OfflinePlayFailure.serverFailed;
    case OfflineOpenStep.player:
      return error is TimeoutException
          ? OfflinePlayFailure.timedOut
          : OfflinePlayFailure.playerRejected;
  }
}

/// What the error panel says. It has a Close and a Delete download button
/// under it, so only a download that is actually damaged is called one to
/// delete.
String offlinePlayFailureMessage(OfflinePlayFailure failure) {
  switch (failure) {
    case OfflinePlayFailure.filesMissing:
      return "This download's files are missing from your device. Delete it "
          'and download the episode again.';
    case OfflinePlayFailure.serverFailed:
      return 'The app could not start its offline player. Close the app, '
          'open it again and play this download once more.';
    case OfflinePlayFailure.playerRejected:
      return 'The player could not read this download. Delete it and '
          'download the episode again.';
    case OfflinePlayFailure.timedOut:
      return 'This download took too long to open. Close it and try again.';
    case OfflinePlayFailure.stoppedMidPlay:
      return 'Playback failed partway through. Delete this download and '
          'fetch it again.';
  }
}

/// The line that goes to crash reporting with the error: the cause and which
/// download, so a report can be read without the device.
String offlineFailureReport(OfflinePlayFailure failure, String downloadKey) =>
    'Offline player, ${failure.name}, download $downloadKey';
