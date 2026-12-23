import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/manga/chapter_gate.dart';
import 'package:suraj_anime/app/data/offline/download_gate.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_runner.dart';

/// A promo that stood in for a blocked or unfilled rewarded ad pays exactly
/// what the ad would have: the 45-minute window and the unlock (or the one
/// download it was asked for).
void main() {
  test('download: the promo counts as the one ad', () async {
    var earned = 0;
    final ok = await runDownloadGate(
      adsEnabled: () => true,
      confirm: () async => UnlockChoice.watchAd,
      showAd: () async => null, // AdMob blocked
      adUnavailable: () async => UnlockChoice.promoEarned,
      openVip: () async {},
      onEarned: () => earned++,
      onSkipped: () {},
    );
    expect(ok, isTrue);
    expect(earned, 1);
  });

  test('download: a dismissed blocked screen downloads nothing', () async {
    var earned = 0;
    final ok = await runDownloadGate(
      adsEnabled: () => true,
      confirm: () async => UnlockChoice.watchAd,
      showAd: () async => null,
      adUnavailable: () async => UnlockChoice.dismissed,
      openVip: () async {},
      onEarned: () => earned++,
      onSkipped: () {},
    );
    expect(ok, isFalse);
    expect(earned, 0);
  });

  test('chapter: the promo unlocks like the video', () async {
    var earned = 0;
    final ok = await runChapterUnlock(
      adsEnabled: () => true,
      confirm: () async => UnlockChoice.watchAd,
      adUnavailable: () async => UnlockChoice.promoEarned,
      showAd: () async => RewardedAdOutcome.unavailable,
      openVip: () async {},
      onEarned: () => earned++,
      notice: (_, __) {},
    );
    expect(ok, isTrue);
    expect(earned, 1);
  });

  test('chapter: retry from the blocked screen loads the ad again', () async {
    var ads = 0;
    final outcomes = [
      RewardedAdOutcome.unavailable,
      RewardedAdOutcome.earned,
    ];
    final ok = await runChapterUnlock(
      adsEnabled: () => true,
      confirm: () async => UnlockChoice.watchAd,
      adUnavailable: () async => UnlockChoice.retry,
      showAd: () async => outcomes[ads++],
      openVip: () async {},
      onEarned: () {},
      notice: (_, __) {},
    );
    expect(ok, isTrue);
    expect(ads, 2);
  });
}
