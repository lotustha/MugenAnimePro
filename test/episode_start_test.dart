import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/episode_start.dart';

/// The order an episode start runs in.
///
/// From the server log of 2026-12-13: the app asked for the players of
/// "Apothecary Diaries S3 ep 8" sixteen seconds after S1 ep 1, and was told
/// there were none (`videoMissing: true`). By then a free viewer had already
/// sat through the rewarded video for it, the episode had been written to
/// their watched list, and the player was left on S1 ep 1's source under the
/// S3 ep 8 title.
///
/// What is pinned here is the ORDER, because the controller that supplies the
/// steps needs GetX, a webview and the ad SDK to exist, and none of the cases
/// that matter can be reached by hand without a title whose video is missing.
void main() {
  final playable = EpisodeInfo(status: true, subServers: [
    Server(
        id: 'sub-1',
        serverId: 'https://embed.example/1',
        label: '1',
        type: 'sub'),
  ]);

  /// The body the backend sent for S3 ep 8, parsed as the app parses it.
  final missing = EpisodeInfo.fromJson({
    'status': false,
    'videoMissing': true,
    'episodeNumber': null,
    'referer': 'https://animesky.app/',
    'subServers': [],
    'dubServers': [],
    'rawServers': [],
  });

  /// One run with every step recorded in the order it happened.
  Future<(EpisodeStartOutcome, List<String>)> run({
    required bool needsUnlock,
    required EpisodeInfo info,
    bool unlockPasses = true,
    bool Function()? pageOpen,
    bool Function()? stillShowing,
  }) async {
    final steps = <String>[];
    final outcome = await runEpisodeStart(
      needsUnlock: needsUnlock,
      fetchServers: () async {
        steps.add('fetch');
        return info;
      },
      unlock: () async {
        steps.add('unlock');
        return unlockPasses;
      },
      showEpisode: () => steps.add('show'),
      pageOpen: pageOpen ?? () => true,
      stillShowing: stillShowing ?? () => true,
      play: (_) => steps.add('play'),
      fail: (_) => steps.add('fail'),
    );
    return (outcome, steps);
  }

  group('a viewer who owes an ad', () {
    test('is asked for it only after the servers are known to exist',
        () async {
      final (outcome, steps) = await run(needsUnlock: true, info: playable);

      expect(steps, ['fetch', 'unlock', 'show', 'play']);
      expect(outcome, EpisodeStartOutcome.playing);
    });

    test('is never shown an ad for an episode with nothing to play', () async {
      final (outcome, steps) = await run(needsUnlock: true, info: missing);

      // No 'unlock'. And 'show' before 'fail': the page moves to the episode
      // -- which is what tears the previous player down -- and then says why.
      expect(steps, ['fetch', 'show', 'fail']);
      expect(outcome, EpisodeStartOutcome.unavailable);
    });

    test('who turns the unlock down changes nothing on screen', () async {
      final (outcome, steps) =
          await run(needsUnlock: true, info: playable, unlockPasses: false);

      // The episode they were watching is still up: no 'show', so nothing was
      // torn down, and no 'play', so nothing was marked watched.
      expect(steps, ['fetch', 'unlock']);
      expect(outcome, EpisodeStartOutcome.declined);
    });

    test('has the servers fetched once, not again after the ad', () async {
      final (_, steps) = await run(needsUnlock: true, info: playable);

      expect(steps.where((s) => s == 'fetch'), hasLength(1));
    });
  });

  group('a viewer who owes nothing (VIP, ad-free window, party pass)', () {
    test('sees the episode switch at once, then its servers', () async {
      final (outcome, steps) = await run(needsUnlock: false, info: playable);

      // 'show' first, as it always was: the spinner answers the tap while the
      // servers are fetched. No gate anywhere.
      expect(steps, ['show', 'fetch', 'play']);
      expect(outcome, EpisodeStartOutcome.playing);
    });

    test('gets the unavailable state, and is not marked as having watched',
        () async {
      final (outcome, steps) = await run(needsUnlock: false, info: missing);

      // 'play' is the only step that records an episode as watched.
      expect(steps, ['show', 'fetch', 'fail']);
      expect(outcome, EpisodeStartOutcome.unavailable);
    });
  });

  group('what counts as nothing to play', () {
    test('an API failure, which carries no reason at all', () async {
      final (outcome, steps) =
          await run(needsUnlock: true, info: EpisodeInfo.unavailable());

      expect(steps, ['fetch', 'show', 'fail']);
      expect(outcome, EpisodeStartOutcome.unavailable);
    });

    test('a status flag with no server behind it', () async {
      final (_, steps) =
          await run(needsUnlock: true, info: EpisodeInfo(status: true));

      expect(steps, isNot(contains('unlock')));
      expect(steps.last, 'fail');
    });

    test('but servers under a false status still play', () async {
      // The old test was `!status && no servers`; a list that arrived is a
      // list that plays, whatever the flag says.
      final info = EpisodeInfo(status: false, dubServers: playable.subServers);
      final (outcome, _) = await run(needsUnlock: true, info: info);

      expect(outcome, EpisodeStartOutcome.playing);
    });

    test('the anikoto shape: no reason flags, one audio group', () async {
      // AnikotoSource builds its EpisodeInfo by hand and never sets
      // hostsDown/videoMissing. It must go through unchanged.
      final anikoto = EpisodeInfo(
        status: true,
        episodeNumber: '4',
        referer: 'https://anikoto.example/',
        dubServers: [
          Server(
              id: 'dub-HD-1',
              serverId: 'https://embed.example/dub?s=tcdn',
              label: 'HD-1',
              type: 'dub'),
        ],
        rawServers: const [],
      );
      final (outcome, steps) = await run(needsUnlock: true, info: anikoto);

      expect(steps, ['fetch', 'unlock', 'show', 'play']);
      expect(outcome, EpisodeStartOutcome.playing);
    });
  });

  group('an answer that arrives too late', () {
    test('the page closed while the servers were being fetched', () async {
      final (outcome, steps) = await run(
          needsUnlock: true, info: playable, pageOpen: () => false);

      // Not even the unlock prompt: there is no page left to raise it over.
      expect(steps, ['fetch']);
      expect(outcome, EpisodeStartOutcome.abandoned);
    });

    test('the page closed while the ad was up', () async {
      var open = true;
      final steps = <String>[];
      final outcome = await runEpisodeStart(
        needsUnlock: true,
        fetchServers: () async => playable,
        unlock: () async {
          open = false; // e.g. the VIP page replaced the route stack
          return true;
        },
        showEpisode: () => steps.add('show'),
        pageOpen: () => open,
        stillShowing: () => true,
        play: (_) => steps.add('play'),
        fail: (_) => steps.add('fail'),
      );

      expect(steps, isEmpty);
      expect(outcome, EpisodeStartOutcome.abandoned);
    });

    test('the viewer moved to another episode during the fetch', () async {
      // The guard NooN's _loadServersFor has: this answer belongs to an
      // episode that is no longer the one on screen, so it must neither play
      // there nor put a failure panel over it.
      for (final info in [playable, missing]) {
        final (outcome, steps) = await run(
            needsUnlock: false, info: info, stillShowing: () => false);

        expect(steps, ['show', 'fetch']);
        expect(outcome, EpisodeStartOutcome.abandoned);
      }
    });

    test('the fetch is awaited, not raced: nothing plays before it answers',
        () async {
      final answer = Completer<EpisodeInfo>();
      final steps = <String>[];
      final done = runEpisodeStart(
        needsUnlock: true,
        fetchServers: () {
          steps.add('fetch');
          return answer.future;
        },
        unlock: () async {
          steps.add('unlock');
          return true;
        },
        showEpisode: () => steps.add('show'),
        pageOpen: () => true,
        stillShowing: () => true,
        play: (_) => steps.add('play'),
        fail: (_) => steps.add('fail'),
      );

      await Future<void>.delayed(Duration.zero);
      expect(steps, ['fetch'], reason: 'the gate waits for the servers');

      answer.complete(missing);
      expect(await done, EpisodeStartOutcome.unavailable);
      expect(steps, ['fetch', 'show', 'fail']);
    });
  });
}
