import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// The line shown when a free user taps "Download all" ([unit] is
/// "chapters" or "episodes").
String downloadAllVipOnlyMessage(String unit) =>
    'Download all is a VIP feature. Download $unit one at a time with a '
    'short ad, or go VIP.';

/// "Download all" is VIP only (owner's rule, 2026-12-16): only a purchased
/// plan (`adsEnabled == false` from the server) may queue a whole series at
/// once. The 45-minute ad-free window is not VIP. A free user who taps it is
/// told so and offered the VIP page; nothing is downloaded and no ad is shown.
Future<void> showDownloadAllVipOnly({required String unit}) async {
  final go = await Get.dialog<bool>(
    Builder(
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Download all is for VIP',
            style: TextStyle(color: AppColors.text, fontSize: 17)),
        content: Text(downloadAllVipOnlyMessage(unit),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now',
                style: TextStyle(color: AppColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child:
                const Text('Go VIP', style: TextStyle(color: AppColors.text)),
          ),
        ],
      ),
    ),
  );
  if (go == true) await Get.toNamed(Routes.VIP_PAGE);
}

/// The one download gate, shared by every place a download can start (the
/// watch-page bar, the offline player's episode drawer):
/// - VIP (`!adsEnabled`): unlimited, nothing to confirm, nothing to watch.
/// - Free: every download is confirmed and paid for with one rewarded video.
///   There is no daily limit, and no download is free -- not inside the
///   45-minute ad-free window either, which covers watching, not downloading
///   (owner's rule, reconfirmed 2026-12-16). The window is not VIP.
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

/// Casting an episode to a TV: one short video, as a download costs (owner
/// rule 2026-12-16): VIP casts free, the ad-free window does not cover it.
/// Same rules and ad path as [gateDownloadWithAdOrVip]; only the words differ.
Future<bool> gateCastWithAdOrVip({required AdsService ads}) {
  return runDownloadGate(
    adsEnabled: () => ads.adsEnabled,
    confirm: () => ads.showUnlockChoice(
      title: 'Cast this episode to your TV?',
      message: ads.vipPurchasable
          ? 'Watch one short video to cast it. '
              'Or go VIP to cast with no ads at all.'
          : 'Watch one short video to cast it.',
    ),
    showAd: () => ads.showRewardedAd(optIn: false),
    adUnavailable: ads.showAdUnavailable,
    openVip: () async {
      await Get.toNamed(Routes.VIP_PAGE);
    },
    onEarned: ads.grantAdFreeWindow,
    onSkipped: () => AppNotice.show(
        title: 'Ad Required',
        message: 'Please watch the full ad to cast this episode.'),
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

      case UnlockChoice.promoEarned:
        // A promo stood in for a blocked or unfilled ad: it is that ad.
        onEarned();
        return true;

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
