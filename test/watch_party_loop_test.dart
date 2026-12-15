import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/party_follow_target.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/utils/party_follow_policy.dart';

/// Records every call the follow engine makes, in order, so a test can
/// assert exactly one player action per decision.
class _RecordingTarget implements PartyFollowTarget {
  final List<String> calls = [];

  @override
  String? currentEpisodePath;
  @override
  int? playheadSeconds;
  @override
  bool paused = false;
  @override
  bool canSeek = true;

  @override
  Future<void> openEpisodeByPath(
    String path, {
    String? animeTitle,
    String? detailUrl,
    String? posterUrl,
  }) async {
    calls.add('open:$path:$animeTitle:$detailUrl:$posterUrl');
  }

  @override
  Future<void> seekTo(int seconds) async => calls.add('seek:$seconds');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> play() async => calls.add('play');
}

void main() {
  const host = HostState(
    episodePath: '/episode/a-1x2/',
    animeTitle: 'Anime A',
    detailUrl: '/anime/a/',
    posterUrl: 'https://img/a.jpg',
    playheadSeconds: 100,
    ageSeconds: 2,
  );

  group('applyFollowAction', () {
    test('switchEpisode opens the host episode with the host anime fields',
        () async {
      final t = _RecordingTarget();
      await applyFollowAction(
          const FollowAction.switchEpisode('/episode/a-1x2/'), t, host);
      expect(t.calls,
          ['open:/episode/a-1x2/:Anime A:/anime/a/:https://img/a.jpg']);
    });

    test('seek calls seekTo with the decided seconds', () async {
      final t = _RecordingTarget();
      await applyFollowAction(const FollowAction.seek(102), t, host);
      expect(t.calls, ['seek:102']);
    });

    test('pause and play call their player methods', () async {
      final t = _RecordingTarget();
      await applyFollowAction(FollowAction.pause, t, host);
      await applyFollowAction(FollowAction.play, t, host);
      expect(t.calls, ['pause', 'play']);
    });

    test('none and episodeOnly touch nothing', () async {
      final t = _RecordingTarget();
      await applyFollowAction(FollowAction.none, t, host);
      await applyFollowAction(FollowAction.episodeOnly, t, host);
      expect(t.calls, isEmpty);
    });
  });

  test('HostEpisode keeps the fields the host poll needs', () {
    const e = HostEpisode(
      episodePath: '/episode/a-1x3/',
      animeTitle: 'Anime A',
      detailUrl: '/anime/a/',
      posterUrl: 'https://img/a.jpg',
    );
    expect(e.episodePath, '/episode/a-1x3/');
    expect(e.animeTitle, 'Anime A');
    expect(e.detailUrl, '/anime/a/');
    expect(e.posterUrl, 'https://img/a.jpg');
  });

  test('nextPollDelay returns 15s when FCM is healthy, 5s otherwise', () {
    expect(nextPollDelay(fcmHealthy: true), const Duration(seconds: 15));
    expect(nextPollDelay(fcmHealthy: false), const Duration(seconds: 5));
    expect(nextPollDelay(fcmHealthy: true), isNot(const Duration(seconds: 5)));
  });

  test('shouldPollNow enforces a 1000ms floor since the last poll', () {
    expect(shouldPollNow(nowMs: 5000, lastPollMs: 4200), isFalse);
    expect(shouldPollNow(nowMs: 5000, lastPollMs: 4000), isTrue);
    expect(shouldPollNow(nowMs: 5000, lastPollMs: 3000), isTrue);
  });
}
