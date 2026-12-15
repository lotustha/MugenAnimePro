import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// Why a rewarded-ad attempt ended.
enum RewardedAdOutcome {
  /// Reward granted.
  earned,

  /// User backed out of the loading dialog before the ad ran.
  cancelled,

  /// Ad was shown but closed early, so no reward.
  skipped,

  /// No ad could be fetched at all (ad blocker, private DNS, or no fill).
  unavailable,
}

/// Shows a loading dialog, runs [show] (the rewarded ad), and reports why it
/// ended. Shared by the episode unlock and the party join gate so neither
/// leaves the screen dead while AdMob spends up to ~10 s initialising and
/// polling for inventory.
///
/// [show] returns the `AdsService.showRewardedAd` triple: `true` earned,
/// `false` closed early, `null` no inventory.
Future<RewardedAdOutcome> runRewardedAdWithLoading({
  required Future<bool?> Function() show,
  required String loadingText,
}) async {
  // Race the ad against an explicit cancel completer. Needed because the
  // rewarded ad's native Activity launches very quickly and starts capturing
  // back-button events; without this race we'd be stuck on `await show()`
  // even after the user has dismissed the loading dialog.
  final cancelCompleter = Completer<void>();
  Get.dialog(
    PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !cancelCompleter.isCompleted) {
          cancelCompleter.complete();
        }
      },
      child: Center(
        child: Card(
          color: AppColors.surface,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Progress: one of the places the accent belongs.
                const CircularProgressIndicator(color: AppColors.brand),
                const SizedBox(height: 16),
                Text(loadingText,
                    style: const TextStyle(color: AppColors.textMuted)),
              ],
            ),
          ),
        ),
      ),
    ),
    barrierDismissible: false,
  );

  final rewarded = await Future.any<bool?>([
    show(),
    cancelCompleter.future.then((_) => null),
  ]);
  final userCancelled = cancelCompleter.isCompleted;
  if (userCancelled) {
    // onPopInvokedWithResult only fires once the dialog route has already
    // been removed, so there is nothing left to close: popping here again
    // would take the page underneath the dialog (watch page, party list).
    return RewardedAdOutcome.cancelled;
  }
  // Close the loading dialog via Navigator directly. Get.isDialogOpen /
  // Get.back() get out of sync after the ad's native Activity has paused &
  // resumed FlutterActivity, leaving the dialog visible after the ad completes.
  final overlayCtx = Get.overlayContext;
  if (overlayCtx != null && Navigator.canPop(overlayCtx)) {
    Navigator.pop(overlayCtx);
  }

  if (rewarded == false) return RewardedAdOutcome.skipped;
  // null = nothing to show (blocked or no fill); true = reward earned.
  return rewarded == null
      ? RewardedAdOutcome.unavailable
      : RewardedAdOutcome.earned;
}
