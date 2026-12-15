import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/utils/party_follow_policy.dart';

void main() {
  final now = DateTime(2026, 9, 1, 12);
  HostState host({
    String path = '/episode/a-1x1/',
    int? at = 100,
    bool paused = false,
    int? age = 2,
  }) =>
      HostState(
        episodePath: path,
        playheadSeconds: at,
        paused: paused,
        ageSeconds: age,
      );
  FollowAction go({
    HostState? h,
    String mine = '/episode/a-1x1/',
    int? my = 100,
    bool myPaused = false,
    bool canSeek = true,
    bool following = true,
    DateTime? pausedAt,
  }) =>
      decideFollow(
        host: h ?? host(),
        myEpisodePath: mine,
        myPlayhead: my,
        myPaused: myPaused,
        canSeek: canSeek,
        following: following,
        userPausedAt: pausedAt,
        now: now,
      );

  test('not following -> none',
      () => expect(go(following: false).kind, FollowKind.none));

  test('different episode -> switchEpisode', () {
    final a = go(h: host(path: '/episode/a-1x2/'));
    expect(a.kind, FollowKind.switchEpisode);
    expect(a.episodePath, '/episode/a-1x2/');
  });

  /// What a host sitting on an episode with no video relies on: they keep
  /// reporting the room's episode with no time (partyPollPlayhead), and a
  /// follower must be left exactly where they are -- not seeked, and not
  /// paused or resumed off a `paused` flag that came with no clock.
  test('host reports no time -> none, whatever the pause flags and drift', () {
    expect(go(h: host(at: null), my: 900).kind, FollowKind.none);
    expect(go(h: host(at: null, paused: true), my: 900).kind, FollowKind.none);
    expect(go(h: host(at: null), my: 900, myPaused: true).kind,
        FollowKind.none);
  });

  test('cannot seek -> episodeOnly, even with drift',
      () => expect(go(canSeek: false, my: 0).kind, FollowKind.episodeOnly));

  test('host paused, I am playing -> pause',
      () => expect(go(h: host(paused: true), myPaused: false).kind,
          FollowKind.pause));

  test(
      'host playing, I paused myself 3s ago -> none (grace)',
      () => expect(
          go(
            myPaused: true,
            pausedAt: now.subtract(const Duration(seconds: 3)),
          ).kind,
          FollowKind.none));

  test(
      'host playing, I paused 30s ago -> play',
      () => expect(
          go(
            myPaused: true,
            pausedAt: now.subtract(const Duration(seconds: 30)),
          ).kind,
          FollowKind.play));

  test('drift within dead-band -> none; beyond -> seek to host+age', () {
    expect(go(my: 105).kind, FollowKind.none); // target 102, drift 3
    final s = go(my: 90); // target 102, drift 12
    expect(s.kind, FollowKind.seek);
    expect(s.seconds, 102);
  });

  test('host paused: target ignores age', () {
    final s = go(
      h: host(paused: true, at: 50, age: 40),
      myPaused: true,
      my: 80,
      pausedAt: now.subtract(const Duration(minutes: 1)),
    );
    expect(s.kind, FollowKind.seek);
    expect(s.seconds, 50);
  });

  test('no host playhead -> none',
      () => expect(go(h: host(at: null)).kind, FollowKind.none));

  test('unknown my playhead -> none',
      () => expect(go(my: null).kind, FollowKind.none));

  test('partyPollDelay: 5s when syncing, else the room default', () {
    expect(partyPollDelay(fcmHealthy: true, syncing: true),
        const Duration(seconds: 5));
    expect(partyPollDelay(fcmHealthy: true, syncing: false),
        const Duration(seconds: 15));
    expect(partyPollDelay(fcmHealthy: false, syncing: false),
        const Duration(seconds: 5));
  });

  test('followFailureEndsFollowing: only a failed episode switch drops the '
      'member to Free watch; seek/pause/play are retried next poll', () {
    expect(followFailureEndsFollowing(FollowKind.switchEpisode), isTrue);
    expect(followFailureEndsFollowing(FollowKind.seek), isFalse);
    expect(followFailureEndsFollowing(FollowKind.pause), isFalse);
    expect(followFailureEndsFollowing(FollowKind.play), isFalse);
    expect(followFailureEndsFollowing(FollowKind.none), isFalse);
    expect(followFailureEndsFollowing(FollowKind.episodeOnly), isFalse);
  });
}
