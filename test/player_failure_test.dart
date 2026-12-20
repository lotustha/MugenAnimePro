import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/player_failure.dart';
import 'package:suraj_anime/app/utils/player_failure_icon.dart';

/// What the viewer is told when an episode has nothing to play.
///
/// The backend had been sending `videoMissing` and `hostsDown` for weeks and
/// the app read neither: every empty answer was "Check your connection and
/// try again", including for a video the host simply did not have yet.
void main() {
  group('failureForEpisodeInfo', () {
    test('the body the backend sent for an episode with no file', () {
      // Verbatim from the server log, 2026-12-13 (Apothecary Diaries S3 ep 8).
      final info = EpisodeInfo.fromJson({
        'status': false,
        'videoMissing': true,
        'episodeNumber': null,
        'referer': 'https://animesky.app/',
        'subServers': [],
        'dubServers': [],
        'rawServers': [],
      });

      expect(failureForEpisodeInfo(info), PlayerFailure.videoMissing);
    });

    test('a host outage is named as one', () {
      final info = EpisodeInfo.fromJson({'status': false, 'hostsDown': true});

      expect(failureForEpisodeInfo(info), PlayerFailure.hostsDown);
    });

    test('"no file" outranks "host down" when both are set', () {
      // Waiting a few minutes, which is what the outage copy suggests, does
      // nothing for a video that is not there.
      final info = EpisodeInfo(
          status: false, hostsDown: true, videoMissing: true);

      expect(failureForEpisodeInfo(info), PlayerFailure.videoMissing);
    });

    test('an API failure gives no reason, so none is invented', () {
      expect(failureForEpisodeInfo(EpisodeInfo.unavailable()),
          PlayerFailure.noSource);
      expect(failureForEpisodeInfo(EpisodeInfo.fromJson(null)),
          PlayerFailure.noSource);
    });

    test('an answer from our API with no servers is not a connection problem',
        () {
      // 2026-12-20: the backend answered `{"success": false}` for a slug it
      // could not fetch, and the viewer was told to check their connection.
      expect(
          failureForEpisodeInfo(EpisodeInfo.unavailable(serverAnswered: true)),
          PlayerFailure.serverFault);
      expect(
          failureForEpisodeInfo(
              EpisodeInfo.fromJson(null, serverAnswered: true)),
          PlayerFailure.serverFault);
    });

    test('the backend\'s own reason outranks "it answered"', () {
      expect(
          failureForEpisodeInfo(EpisodeInfo(
              status: false, videoMissing: true, serverAnswered: true)),
          PlayerFailure.videoMissing);
      expect(
          failureForEpisodeInfo(EpisodeInfo(
              status: false, hostsDown: true, serverAnswered: true)),
          PlayerFailure.hostsDown);
    });

    test('anikoto never sends the reason flags', () {
      // AnikotoSource.servers builds this by hand when both audio types come
      // back empty. With neither request answered it is the plain reason;
      // once /watch has answered it is ours (test/episode_answer_test.dart).
      EpisodeInfo info({required bool answered}) => EpisodeInfo(
            status: false,
            episodeNumber: '4',
            referer: 'https://anikoto.example/',
            serverAnswered: answered,
            subServers: const [],
            dubServers: const [],
            rawServers: const [],
          );

      expect(failureForEpisodeInfo(info(answered: false)),
          PlayerFailure.noSource);
      expect(failureForEpisodeInfo(info(answered: true)),
          PlayerFailure.serverFault);
    });
  });

  group('playerFailureCopy', () {
    test('only a plain failure blames the connection', () {
      for (final failure in PlayerFailure.values) {
        final message = playerFailureCopy(failure).message.toLowerCase();
        expect(message.contains('connection'),
            failure == PlayerFailure.noSource,
            reason: '$failure: "$message"');
      }
    });

    test('a failure on our side says so, and what to do instead', () {
      final message = playerFailureCopy(PlayerFailure.serverFault).message;

      expect(message, contains('not available right now'));
      expect(message, contains('on our side'));
      expect(message, contains('another episode'));
      // Nothing that reads as "your network": that was the complaint.
      for (final word in ['connection', 'internet', 'wifi', 'network']) {
        expect(message.toLowerCase(), isNot(contains(word)), reason: word);
      }
      // House style for anything the viewer reads.
      expect(message, isNot(contains('\u2014')));
    });

    test('only a plain failure is drawn as no wifi', () {
      // The notice used wifi_off for every reason but a missing video, so a
      // dead host and a failing API both looked like the viewer's network.
      for (final failure in PlayerFailure.values) {
        expect(playerFailureIcon(failure) == Icons.wifi_off_rounded,
            failure == PlayerFailure.noSource,
            reason: '$failure');
      }
      expect(playerFailureIcon(PlayerFailure.videoMissing),
          Icons.videocam_off_rounded);
      expect(playerFailureIcon(PlayerFailure.serverFault),
          Icons.cloud_off_rounded);
    });

    test('only a renderer crash offers to reload the player', () {
      // Every other failure has nothing loaded worth reloading -- and when the
      // button reloaded anyway, what came back was the previous episode.
      for (final failure in PlayerFailure.values) {
        expect(playerFailureCopy(failure).reloadsPlayer,
            failure == PlayerFailure.rendererCrashed,
            reason: '$failure');
      }
    });

    test('every reason has something to say and a button to press', () {
      for (final failure in PlayerFailure.values) {
        final copy = playerFailureCopy(failure);
        expect(copy.message, isNotEmpty, reason: '$failure');
        expect(copy.action, isNotEmpty, reason: '$failure');
      }
    });

    test('a missing video does not promise it will be back in minutes', () {
      final missing = playerFailureCopy(PlayerFailure.videoMissing).message;
      final down = playerFailureCopy(PlayerFailure.hostsDown).message;

      expect(missing, isNot(contains('minutes')));
      expect(down, contains('minutes'));
    });
  });

  // What WatchPlayer draws, and what the controller means by "a video is up".
  group('playerAreaFor', () {
    const old = 'https://embed.example/previous-episode';

    PlayerArea area({
      bool loading = false,
      bool failed = false,
      bool native = false,
      String? link,
    }) =>
        playerAreaFor(
            loading: loading,
            failed: failed,
            nativeOnScreen: native,
            link: link);

    test('a failure is shown even when a source is still set', () {
      // The bug: an episode with no servers failed while the previous
      // episode's source was still in place. Whatever else changes, a failed
      // player must never resolve to the webview.
      expect(area(failed: true, link: old), PlayerArea.failed);
    });

    test('a failure is shown when there is no source at all', () {
      // The source is cleared on an episode switch now, so this is the state
      // an unavailable episode lands in. It used to fall into "Select an
      // episode", with the reason shown nowhere.
      expect(area(failed: true, link: null), PlayerArea.failed);
      expect(area(failed: true, link: ''), PlayerArea.failed);
    });

    test('the spinner outranks everything while something is starting', () {
      expect(area(loading: true, failed: true, link: old), PlayerArea.loading);
      expect(area(loading: true, link: null), PlayerArea.loading);
      expect(area(loading: true, native: true, link: old), PlayerArea.loading);
    });

    test('no source and no failure is the placeholder', () {
      for (final link in [null, '', 'error']) {
        expect(area(link: link), PlayerArea.empty, reason: 'link: $link');
      }
    });

    test('a webview needs a source, no failure and nothing loading', () {
      expect(area(link: old), PlayerArea.video);
    });

    // The native player. `failed` is the web player's word about itself, and
    // the view never let it take a native player off the screen.
    test('a native player holding the episode is a video', () {
      expect(area(native: true, link: old), PlayerArea.video);
      expect(area(native: true, failed: true, link: old), PlayerArea.video,
          reason: 'a late failure from the webview it replaced');
    });

    // An episode with no servers releases the native player AND clears the
    // source. If either were ever missed, the other must still be enough to
    // keep the previous episode off the screen.
    test('a native player with no source behind it is not a video', () {
      expect(area(native: true, failed: true, link: null), PlayerArea.failed);
      expect(area(native: true, link: null), PlayerArea.empty);
      expect(area(native: true, link: 'error'), PlayerArea.empty);
    });
  });
}
