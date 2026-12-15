import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';

void main() {
  test('normalizeInviteCode accepts a valid code in any case/whitespace', () {
    expect(normalizeInviteCode(' abc234 '), 'ABC234');
  });
  test('normalizeInviteCode rejects wrong length and excluded glyphs', () {
    expect(normalizeInviteCode('ABC23'), isNull);
    expect(normalizeInviteCode('ABC2340'), isNull);
    expect(normalizeInviteCode('ABC10I'), isNull); // 0,1,I not in alphabet
  });
  test('canSendMessage enforces the 2s cooldown', () {
    expect(canSendMessage(nowMs: 5000, lastSentMs: null), isTrue);
    expect(canSendMessage(nowMs: 5000, lastSentMs: 3500), isFalse);
    expect(canSendMessage(nowMs: 5500, lastSentMs: 3500), isTrue);
    expect(sendCooldownRemainingMs(nowMs: 5000, lastSentMs: 3500), 500);
    expect(sendCooldownRemainingMs(nowMs: 6000, lastSentMs: 3500), 0);
  });

  WatchParty party(int id,
          {int viewers = 0,
          String title = '',
          String anime = '',
          String host = '',
          bool private = false,
          bool vip = false}) =>
      WatchParty(
          id: id,
          hostUid: 'h$id',
          title: title,
          animeTitle: anime,
          detailUrl: '/a/$id',
          episodePath: '/e/$id',
          posterUrl: '',
          isPrivate: private,
          memberCount: viewers,
          hostName: host,
          hostIsVip: vip);

  test('partyHostedBy: only a non-empty uid equal to hostUid is the host', () {
    final p = party(7);
    expect(partyHostedBy(p, 'h7'), isTrue);
    expect(partyHostedBy(p, 'h8'), isFalse);
    expect(partyHostedBy(p, null), isFalse);
    expect(partyHostedBy(p, ''), isFalse);
  });
  test('partyHostedBy: a party with no hostUid has no host, even for ""', () {
    final orphan = WatchParty(
        id: 1,
        hostUid: '',
        title: '',
        animeTitle: '',
        detailUrl: '',
        episodePath: '',
        posterUrl: '',
        isPrivate: false,
        memberCount: 0,
        hostName: '',
        hostIsVip: false);
    expect(partyHostedBy(orphan, ''), isFalse);
    expect(partyHostedBy(orphan, null), isFalse);
  });

  test('sortPartiesByViewers: most viewers first, VIP host breaks ties', () {
    final sorted = sortPartiesByViewers([
      party(1, viewers: 2),
      party(2, viewers: 9),
      party(3, viewers: 2, vip: true),
      party(4, viewers: 0),
    ]);
    expect(sorted.map((p) => p.id).toList(), [2, 3, 1, 4]);
  });

  test('sortPartiesByViewers does not mutate its input', () {
    final input = [party(1, viewers: 1), party(2, viewers: 5)];
    sortPartiesByViewers(input);
    expect(input.map((p) => p.id).toList(), [1, 2]);
  });

  test('publicParties keeps only public rooms, sorted by viewers', () {
    final out = publicParties([
      party(1, viewers: 1, private: true),
      party(2, viewers: 3),
      party(3, viewers: 7),
    ]);
    expect(out.map((p) => p.id).toList(), [3, 2]);
  });

  test('filterParties matches title, anime and host, case-insensitively', () {
    final all = [
      party(1, title: 'Naruto night', anime: 'Naruto', host: 'Nisuuu'),
      party(2, title: 'chill', anime: 'One Piece', host: 'Zoro fan'),
      party(3, title: 'late', anime: 'Bleach', host: 'ichigo', private: true),
    ];
    expect(filterParties(all, '').map((p) => p.id), [1, 2, 3]);
    expect(filterParties(all, '  ').map((p) => p.id), [1, 2, 3]);
    expect(filterParties(all, 'naru').map((p) => p.id), [1]);
    expect(filterParties(all, 'PIECE').map((p) => p.id), [2]);
    expect(filterParties(all, 'ichi').map((p) => p.id), [3]);
    expect(filterParties(all, 'nothing'), isEmpty);
  });

  test('filterParties keeps the viewer ordering of its input', () {
    final all = [
      party(1, viewers: 9, anime: 'Naruto'),
      party(2, viewers: 1, anime: 'Naruto'),
    ];
    expect(filterParties(all, 'nar').map((p) => p.id), [1, 2]);
  });

  test('partyEpisodeLabel reads the episode out of the path', () {
    WatchParty at(String path) => WatchParty(
        id: 1,
        hostUid: 'h',
        title: '',
        animeTitle: '',
        detailUrl: '',
        episodePath: path,
        posterUrl: '');
    expect(partyEpisodeLabel(at('/episode/naruto-shippuden-1x12/')), 'Ep 12');
    expect(partyEpisodeLabel(at('/episode/one-piece-01x7')), 'Ep 7');
    expect(partyEpisodeLabel(at('/episode/jujutsu-kaisen-2x3/')), 'S2 · Ep 3');
    expect(partyEpisodeLabel(at('/series/naruto-shippuden/')), isNull);
    expect(partyEpisodeLabel(at('/movie/your-name/')), isNull);
    expect(partyEpisodeLabel(at('')), isNull);
  });

  group('shouldResumeFollowing', () {
    test('a Free-watch member returns to Following when the host switches', () {
      expect(
          shouldResumeFollowing(
              previousHostPath: '/episode/a-1x1/',
              hostPath: '/episode/a-1x2/',
              following: false,
              isHost: false),
          isTrue);
    });
    test('no resume while the host stays on the same episode', () {
      expect(
          shouldResumeFollowing(
              previousHostPath: '/episode/a-1x1/',
              hostPath: '/episode/a-1x1/',
              following: false,
              isHost: false),
          isFalse);
    });
    test('the first host report (no previous path) never flips the mode', () {
      expect(
          shouldResumeFollowing(
              previousHostPath: null,
              hostPath: '/episode/a-1x2/',
              following: false,
              isHost: false),
          isFalse);
    });
    test('already following or the host itself: nothing to resume', () {
      expect(
          shouldResumeFollowing(
              previousHostPath: '/episode/a-1x1/',
              hostPath: '/episode/a-1x2/',
              following: true,
              isHost: false),
          isFalse);
      expect(
          shouldResumeFollowing(
              previousHostPath: '/episode/a-1x1/',
              hostPath: '/episode/a-1x2/',
              following: false,
              isHost: true),
          isFalse);
    });
    test('an empty host path (legacy row) is not a switch', () {
      expect(
          shouldResumeFollowing(
              previousHostPath: '/episode/a-1x1/',
              hostPath: '',
              following: false,
              isHost: false),
          isFalse);
    });
  });

  group('hostPollEpisodePath', () {
    test('a queued switch always goes out, even one the server refused', () {
      expect(
          hostPollEpisodePath(
              pending: '/episode/a-1x2/',
              current: '/episode/a-1x2/',
              refused: '/episode/a-1x2/'),
          '/episode/a-1x2/');
    });
    test('the on-screen path rides on a plain host poll', () {
      expect(
          hostPollEpisodePath(
              pending: null, current: '/episode/a-1x2/', refused: null),
          '/episode/a-1x2/');
    });
    test('the path the VIP gate refused is omitted until it changes', () {
      expect(
          hostPollEpisodePath(
              pending: null,
              current: '/episode/a-1x2/',
              refused: '/episode/a-1x2/'),
          isNull);
      expect(
          hostPollEpisodePath(
              pending: null,
              current: '/episode/a-1x3/',
              refused: '/episode/a-1x2/'),
          '/episode/a-1x3/');
    });
    test('no path on screen -> nothing to send', () {
      expect(hostPollEpisodePath(pending: null, current: null, refused: null),
          isNull);
      expect(hostPollEpisodePath(pending: null, current: '', refused: null),
          isNull);
    });
  });

  /// The host's playhead is the room's clock. It is only the room's clock for
  /// the episode the room is on -- the last one that actually played on the
  /// host's page.
  group('partyPollPlayhead', () {
    const ep8 = '/episode/a-1x8/';
    const ep9 = '/episode/a-1x9/';

    test('a host on the episode the room is on reports their time', () {
      expect(
          partyPollPlayhead(
              isHost: true,
              onScreenPath: ep8,
              publishedPath: ep8,
              playhead: 312),
          312);
    });

    /// The bug this exists for: the host taps an episode with no video. Their
    /// page shows it at 0:00, the room is still (rightly) on the one before,
    /// and a reported 0 would seek every follower back to its start.
    test('a host looking at an episode the room is not on reports nothing',
        () {
      expect(
          partyPollPlayhead(
              isHost: true, onScreenPath: ep9, publishedPath: ep8, playhead: 0),
          isNull);
    });

    test('nothing has played on the host\'s page yet: nothing to report', () {
      expect(
          partyPollPlayhead(
              isHost: true,
              onScreenPath: ep8,
              publishedPath: null,
              playhead: 0),
          isNull);
      expect(
          partyPollPlayhead(
              isHost: true,
              onScreenPath: null,
              publishedPath: null,
              playhead: 0),
          isNull);
    });

    test('a member always reports their own, whatever they are looking at',
        () {
      expect(
          partyPollPlayhead(
              isHost: false,
              onScreenPath: ep9,
              publishedPath: ep8,
              playhead: 45),
          45);
      expect(
          partyPollPlayhead(
              isHost: false,
              onScreenPath: ep8,
              publishedPath: null,
              playhead: null),
          isNull);
    });

    /// What the two host fields say together while the host sits on an
    /// episode that has no video: the room's path stays the published one and
    /// no time rides with it, so a follower is neither moved nor seeked.
    test('host on an unavailable episode: old path, no time', () {
      expect(
          hostPollEpisodePath(pending: null, current: ep8, refused: null), ep8);
      expect(
          partyPollPlayhead(
              isHost: true, onScreenPath: ep9, publishedPath: ep8, playhead: 0),
          isNull);
    });
  });

  test('shouldSkipFollowDispatch: no target, host, or a switch still loading',
      () {
    expect(
        shouldSkipFollowDispatch(
            hasTarget: true, isHost: false, switchInFlight: false),
        isFalse);
    expect(
        shouldSkipFollowDispatch(
            hasTarget: false, isHost: false, switchInFlight: false),
        isTrue);
    expect(
        shouldSkipFollowDispatch(
            hasTarget: true, isHost: true, switchInFlight: false),
        isTrue,
        reason: 'hosts follow nobody');
    expect(
        shouldSkipFollowDispatch(
            hasTarget: true, isHost: false, switchInFlight: true),
        isTrue,
        reason: 'a second decision during a switch would re-order it');
  });

  test(
      'partyPassCoversEpisode only for the party episode while mounted with a pass',
      () {
    expect(
        partyPassCoversEpisode(
            partyMounted: true,
            hasPass: true,
            episodePath: '/e/1',
            partyEpisodePath: '/e/1'),
        isTrue);
    expect(
        partyPassCoversEpisode(
            partyMounted: true,
            hasPass: true,
            episodePath: '/e/2',
            partyEpisodePath: '/e/1'),
        isFalse);
    expect(
        partyPassCoversEpisode(
            partyMounted: true,
            hasPass: false,
            episodePath: '/e/1',
            partyEpisodePath: '/e/1'),
        isFalse);
    expect(
        partyPassCoversEpisode(
            partyMounted: false,
            hasPass: true,
            episodePath: '/e/1',
            partyEpisodePath: '/e/1'),
        isFalse);
    expect(
        partyPassCoversEpisode(
            partyMounted: true,
            hasPass: true,
            episodePath: '',
            partyEpisodePath: ''),
        isFalse,
        reason: 'two blank paths must not read as a match');
  });
  test('hostMaySwitchEpisode requires host + VIP', () {
    expect(hostMaySwitchEpisode(isHost: true, isVip: true), isTrue);
    expect(hostMaySwitchEpisode(isHost: true, isVip: false), isFalse);
    expect(hostMaySwitchEpisode(isHost: false, isVip: true), isFalse);
  });

  test("partyEpisodeGateExempt: the follow engine's own switch passes", () {
    expect(
        partyEpisodeGateExempt(
            followSwitching: true,
            hasCurrentEpisode: true,
            sameAsCurrent: false,
            tappedPath: '/watch/other-ep-2',
            partyEpisodePath: '/watch/party-ep-1'),
        isTrue);
  });

  test(
      "partyEpisodeGateExempt: the page's first episode is never a switch "
      '(initial autoplay, host re-entry, member deep link)', () {
    expect(
        partyEpisodeGateExempt(
            followSwitching: false,
            hasCurrentEpisode: false,
            sameAsCurrent: false,
            tappedPath: '/watch/party-ep-1',
            partyEpisodePath: '/watch/party-ep-1'),
        isTrue);
    expect(
        partyEpisodeGateExempt(
            followSwitching: false,
            hasCurrentEpisode: false,
            sameAsCurrent: false,
            tappedPath: '/watch/resume-point-ep-7',
            partyEpisodePath: '/watch/party-ep-1'),
        isTrue,
        reason: 'even when autoplay lands on the resume point, nothing was '
            'playing yet -- there is nothing being switched away from');
  });

  test('partyEpisodeGateExempt: re-tapping the playing episode passes', () {
    expect(
        partyEpisodeGateExempt(
            followSwitching: false,
            hasCurrentEpisode: true,
            sameAsCurrent: true,
            tappedPath: '/watch/party-ep-1',
            partyEpisodePath: '/watch/party-ep-1'),
        isTrue);
  });

  test("partyEpisodeGateExempt: opening the party's own episode passes", () {
    expect(
        partyEpisodeGateExempt(
            followSwitching: false,
            hasCurrentEpisode: true,
            sameAsCurrent: false,
            tappedPath: '/watch/party-ep-1',
            partyEpisodePath: '/watch/party-ep-1'),
        isTrue,
        reason: 'spec 2.1 locks switching to ANOTHER episode, not opening '
            'the one the party is on');
  });

  test('partyEpisodeGateExempt: a real switch to another episode is gated',
      () {
    expect(
        partyEpisodeGateExempt(
            followSwitching: false,
            hasCurrentEpisode: true,
            sameAsCurrent: false,
            tappedPath: '/watch/other-ep-2',
            partyEpisodePath: '/watch/party-ep-1'),
        isFalse);
  });

  test('partyEpisodeGateExempt: blank paths never match', () {
    expect(
        partyEpisodeGateExempt(
            followSwitching: false,
            hasCurrentEpisode: true,
            sameAsCurrent: false,
            tappedPath: '',
            partyEpisodePath: ''),
        isFalse,
        reason: 'a legacy party row with no episodePath must not exempt an '
            'episode whose link produced no path');
  });
}
