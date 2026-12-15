import 'package:get/get.dart';

import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// The one download gate, shared by every place a download can start (the
/// watch-page bar, the offline player's episode drawer):
/// - VIP (`!adsEnabled`): unlimited, nothing to confirm, nothing to watch.
/// - Free: every download is confirmed and paid for with one rewarded video.
///   There is no daily limit, and no download is free -- not inside the
///   45-minute ad-free window either, which covers watching, not downloading.
///
/// Only a fresh start comes through here: resume/retry of a paused or failed
/// download skips the gate (its video was watched when it was first started).
Future<bool> gateDownloadWithAdOrVip({required AdsService ads}) {
  return runDownloadGate(
    adsEnabled: () => ads.adsEnabled,
    confirm: () => ads.showUnlockChoice(
      title: 'Download this episode?',
      message: ads.vipPurchasable
          ? 'Watch one short video to download it. '
              'Or go VIP for downloads with no ads at all.'
          : 'Watch one short video to download it.',
    ),
    showAd: () => ads.showRewardedAd(optIn: false),
    adUnavailable: ads.showAdUnavailable,
    openVip: () async {
      await Get.toNamed(Routes.VIP_PAGE);
    },
    // The same video buys what every other rewarded video in the app buys.
    onEarned: ads.grantAdFreeWindow,
    onSkipped: () => AppNotice.show(
        title: 'Ad Required',
        message: 'Please watch the full ad to unlock the download.'),
  );
}

/// The gate's rules, with the dialogs and the ad passed in so they are tested
/// without AdMob or a navigator.
///
/// [showAd] answers as `AdsService.showRewardedAd` does: `true` earned,
/// `false` closed early, `null` nothing could be shown.
Future<bool> runDownloadGate({
  required bool Function() adsEnabled,
  required Future<UnlockChoice> Function() confirm,
  required Future<bool?> Function() showAd,
  required Future<UnlockChoice> Function() adUnavailable,
  required Future<void> Function() openVip,
  required void Function() onEarned,
  required void Function() onSkipped,
}) async {
  if (!adsEnabled()) return true; // VIP

  var choice = await confirm();
  while (true) {
    switch (choice) {
      case UnlockChoice.dismissed:
        return false;

      case UnlockChoice.goVip:
        await openVip();
        // A verified purchase flips adsEnabled; if they bought, carry on.
        return !adsEnabled();

      case UnlockChoice.watchAd:
      case UnlockChoice.retry:
        final result = await showAd();
        if (result == true) {
          onEarned();
          return true;
        }
        if (result == null) {
          // Ad blocker, private DNS, or no fill -- offer retry or VIP rather
          // than handing the download over for free.
          choice = await adUnavailable();
          continue;
        }
        onSkipped();
        return false;
    }
  }
}
