import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart' show UnlockChoice;
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_join_gate.dart';
import 'package:suraj_anime/app/utils/party_passes.dart';

class _Ads implements PartyJoinAds {
  @override
  bool adsEnabled;
  final List<UnlockChoice> choices;
  final bool? reward;
  int vipOpens = 0;
  int rewardedRuns = 0;
  int chooseCalls = 0;

  _Ads({
    this.adsEnabled = true,
    this.choices = const [UnlockChoice.watchAd],
    this.reward = true,
  });

  @override
  Future<UnlockChoice> choose(WatchParty p) async {
    chooseCalls++;
    return choices[rewardedRuns.clamp(0, choices.length - 1)];
  }

  @override
  Future<bool?> rewarded() async {
    rewardedRuns++;
    return reward;
  }

  @override
  Future<UnlockChoice> unavailable(WatchParty p) async =>
      UnlockChoice.dismissed;

  @override
  Future<void> goVip() async {
    vipOpens++;
  }
}

const _p = WatchParty(
  id: 5,
  hostUid: 'h',
  title: 't',
  animeTitle: 'a',
  detailUrl: '/d',
  episodePath: '/e',
  posterUrl: '',
);

void main() {
  setUp(PartyPasses.clear);

  test('ads off -> join, no pass needed', () async {
    final ads = _Ads(adsEnabled: false);
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(PartyPasses.has(5), isFalse);
    expect(ads.chooseCalls, 0);
  });

  test('existing pass -> join without a dialog', () async {
    PartyPasses.grant(5);
    final ads = _Ads();
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(ads.rewardedRuns, 0);
    expect(ads.chooseCalls, 0);
  });

  test('watch ad + reward -> pass granted', () async {
    final ads = _Ads();
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(PartyPasses.has(5), isTrue);
    expect(ads.rewardedRuns, 1);
  });

  test('reward null (unavailable) counts as granted', () async {
    expect(await passPartyJoinGate(_p, ads: _Ads(reward: null)), isTrue);
    expect(PartyPasses.has(5), isTrue);
  });

  test('reward false -> no join, no pass', () async {
    expect(await passPartyJoinGate(_p, ads: _Ads(reward: false)), isFalse);
    expect(PartyPasses.has(5), isFalse);
  });

  test('dismiss -> no join', () async {
    final ads = _Ads(choices: const [UnlockChoice.dismissed]);
    expect(await passPartyJoinGate(_p, ads: ads), isFalse);
    expect(PartyPasses.has(5), isFalse);
    expect(ads.rewardedRuns, 0);
  });

  test('retry behaves like watch ad', () async {
    final ads = _Ads(choices: const [UnlockChoice.retry]);
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(PartyPasses.has(5), isTrue);
    expect(ads.rewardedRuns, 1);
  });

  test('go VIP opens the page; joins only if ads are now off', () async {
    final ads = _Ads(choices: const [UnlockChoice.goVip]);
    expect(await passPartyJoinGate(_p, ads: ads), isFalse);
    expect(ads.vipOpens, 1);
    expect(PartyPasses.has(5), isFalse);
  });

  test('go VIP and ads turned off on return -> join', () async {
    final ads = _VipBuyer();
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(ads.vipOpens, 1);
    // VIP needs no pass: nothing is recorded for the party.
    expect(PartyPasses.has(5), isFalse);
  });

  test('a pass is per party', () async {
    await passPartyJoinGate(_p, ads: _Ads());
    expect(PartyPasses.has(5), isTrue);
    expect(PartyPasses.has(6), isFalse);
  });

  test('a second tap while the gate is running joins the first run', () async {
    final ads = _SlowAds();
    final first = passPartyJoinGate(_p, ads: ads);
    final second = passPartyJoinGate(_p, ads: ads);
    await Future<void>.delayed(Duration.zero);
    expect(ads.chooseCalls, 1);
    expect(ads.rewardedRuns, 1);

    ads.finishAd(true);
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(ads.rewardedRuns, 1);
    expect(PartyPasses.has(5), isTrue);
  });

  test('after the run finishes a new tap starts a fresh gate', () async {
    final ads = _SlowAds();
    final first = passPartyJoinGate(_p, ads: ads);
    await Future<void>.delayed(Duration.zero);
    ads.finishAd(false);
    expect(await first, isFalse);

    final second = passPartyJoinGate(_p, ads: ads);
    await Future<void>.delayed(Duration.zero);
    expect(ads.rewardedRuns, 2);
    ads.finishAd(true);
    expect(await second, isTrue);
  });

  test('in-flight runs are per party', () async {
    final ads = _SlowAds();
    const other = WatchParty(
      id: 6,
      hostUid: 'h',
      title: 't',
      animeTitle: 'a',
      detailUrl: '/d',
      episodePath: '/e',
      posterUrl: '',
    );
    final a = passPartyJoinGate(_p, ads: ads);
    final b = passPartyJoinGate(other, ads: ads);
    await Future<void>.delayed(Duration.zero);
    expect(ads.rewardedRuns, 2);
    ads.finishAd(true);
    expect(await a, isTrue);
    expect(await b, isTrue);
  });
}

/// An ad that stays "loading" until the test finishes it, so two gate calls
/// can overlap the way two quick taps on the party strip do.
class _SlowAds extends _Ads {
  final List<Completer<bool?>> _pending = [];

  @override
  Future<bool?> rewarded() {
    rewardedRuns++;
    final c = Completer<bool?>();
    _pending.add(c);
    return c.future;
  }

  void finishAd(bool? result) {
    for (final c in _pending) {
      if (!c.isCompleted) c.complete(result);
    }
  }
}

/// Simulates a viewer who buys VIP on the page: ads are off when they return.
class _VipBuyer extends _Ads {
  _VipBuyer() : super(choices: const [UnlockChoice.goVip]);

  @override
  Future<void> goVip() async {
    vipOpens++;
    adsEnabled = false;
  }
}
