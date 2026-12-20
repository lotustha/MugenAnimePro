import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/data/offline/offline_play_failure.dart';

/// What the offline player says when a finished download will not open.
///
/// It had one sentence for everything ("This download could not be played.
/// Delete it and download the episode again."), the error behind it was
/// thrown away, and a load that never answered was a spinner for good. So a
/// viewer was told to delete an episode that was fine when the app's own
/// local server had failed to start, and nobody could tell from the reports
/// which of the four it had been.
void main() {
  group('offlineOpenFailure', () {
    test('files that are not on the device', () {
      expect(
          offlineOpenFailure(OfflineOpenStep.files,
              const OfflineFilesMissing(['master.m3u8'])),
          OfflinePlayFailure.filesMissing);
      // The directory could not be read at all: the same thing to the viewer.
      expect(
          offlineOpenFailure(OfflineOpenStep.files,
              const FileSystemException('Permission denied', '/downloads/x')),
          OfflinePlayFailure.filesMissing);
    });

    test('the local media server would not start', () {
      expect(
          offlineOpenFailure(OfflineOpenStep.server,
              const SocketException('Failed to create server socket')),
          OfflinePlayFailure.serverFailed);
    });

    test('the player refused what it was given', () {
      // video_player's own shape for an ExoPlayer source error.
      expect(
          offlineOpenFailure(
              OfflineOpenStep.player,
              PlatformException(
                  code: 'VideoError',
                  message: 'Video player had error '
                      'androidx.media3.exoplayer.ExoPlaybackException: '
                      'Source error')),
          OfflinePlayFailure.playerRejected);
    });

    test('the player never answered', () {
      expect(
          offlineOpenFailure(OfflineOpenStep.player,
              TimeoutException('initialize', offlineOpenTimeout)),
          OfflinePlayFailure.timedOut);
    });

    test('a timeout is only a timeout while the player is opening', () {
      // Nothing else here is given a time limit; a TimeoutException from an
      // earlier step is that step failing, not a slow player.
      expect(
          offlineOpenFailure(OfflineOpenStep.server, TimeoutException('bind')),
          OfflinePlayFailure.serverFailed);
    });
  });

  group('offlinePlayFailureMessage', () {
    test('every cause has its own sentence', () {
      final messages = {
        for (final f in OfflinePlayFailure.values) offlinePlayFailureMessage(f),
      };
      expect(messages, hasLength(OfflinePlayFailure.values.length));
      for (final m in messages) {
        expect(m, isNotEmpty);
        // House style: short, and no em dashes.
        expect(m, isNot(contains('\u2014')), reason: m);
        expect(m.length, lessThan(120), reason: m);
      }
    });

    test('only a damaged download is one to delete', () {
      // The panel has a "Delete download" button under every message. Saying
      // "delete it" when the episode on disk is fine cost viewers a download
      // (and, for a free viewer, the ad they watched for it).
      bool saysDelete(OfflinePlayFailure f) =>
          offlinePlayFailureMessage(f).toLowerCase().contains('delete');

      expect(saysDelete(OfflinePlayFailure.filesMissing), isTrue);
      expect(saysDelete(OfflinePlayFailure.playerRejected), isTrue);
      expect(saysDelete(OfflinePlayFailure.stoppedMidPlay), isTrue);
      expect(saysDelete(OfflinePlayFailure.serverFailed), isFalse);
      expect(saysDelete(OfflinePlayFailure.timedOut), isFalse);
    });

    test('the causes are named in words a viewer would use', () {
      expect(offlinePlayFailureMessage(OfflinePlayFailure.filesMissing),
          contains('missing'));
      expect(offlinePlayFailureMessage(OfflinePlayFailure.timedOut),
          contains('too long'));
      expect(offlinePlayFailureMessage(OfflinePlayFailure.serverFailed),
          contains('open it again'));
    });
  });

  group('offlineFailureReport', () {
    test('names the cause and the download', () {
      final what = offlineFailureReport(
          OfflinePlayFailure.playerRejected, 'one-piece-1x5');
      expect(what, contains('playerRejected'));
      expect(what, contains('one-piece-1x5'));
    });
  });

  group('missingOfflineFiles', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('offline_files_'));
    tearDown(() => dir.deleteSync(recursive: true));

    void write(String name) => File('${dir.path}${Platform.pathSeparator}$name')
        .writeAsStringSync('x');

    test('a whole download has nothing missing', () async {
      for (final name in offlineEssentialFiles) {
        write(name);
      }
      expect(await missingOfflineFiles(dir), isEmpty);
    });

    test('names what is not there', () async {
      write('master.m3u8');
      write(segmentName('v', 0));
      expect(await missingOfflineFiles(dir), ['video.m3u8']);
    });

    test('a directory that is gone is missing everything', () async {
      final gone = Directory('${dir.path}${Platform.pathSeparator}nope');
      expect(await missingOfflineFiles(gone), offlineEssentialFiles);
    });

    test('the names are the ones the downloader writes', () {
      // download_service.dart: master.m3u8 points at video.m3u8, whose first
      // entry is the first video segment.
      expect(
          offlineEssentialFiles, ['master.m3u8', 'video.m3u8', 'v_00000.ts']);
    });
  });
}
