import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../data/global_settings_provider.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// The one gold VIP tone. Shared so the badge, the comment tier tag and the
/// episode list cannot drift apart.
const kVipGold = AppColors.gold;

/// Whether the signed-in viewer is VIP (ad-free), read reactively.
///
/// Reads the same `globalShowAds` predicate as [VipBadge], so a verified
/// purchase updates every call site on the next `/user` pull. Touching `.value`
/// registers the caller with any enclosing [Obx]; call it inside one.
///
/// False when the provider is not registered yet, so a widget built by a test
/// or a deep link before InitialBinding degrades to the free-account look
/// rather than throwing.
bool viewerIsVip() {
  if (!Get.isRegistered<GlobalSettingsProvider>()) return false;
  return !Get.find<GlobalSettingsProvider>().globalShowAds.value;
}

/// Small gold "VIP" pill for the home header.
///
/// Status, not advertising: it renders nothing for free accounts rather than
/// nudging them towards the paywall — the unlock dialog already offers that at
/// the moment it's relevant.
///
/// VIP is read from [GlobalSettingsProvider.globalShowAds], the same predicate
/// the VIP page uses. The server derives it from `proUntil`, so a verified
/// purchase flips it on the next `/user` pull and the [Obx] rebuilds the badge
/// in without an app restart.
class VipBadge extends StatelessWidget {
  static const _gold = kVipGold;

  const VipBadge({super.key});

  @override
  Widget build(BuildContext context) {
    // Guard rather than Get.find directly: this sits in an AppBar that can be
    // built by a widget test or a deep link before InitialBinding has run.
    if (!Get.isRegistered<GlobalSettingsProvider>()) {
      return const SizedBox.shrink();
    }
    final settings = Get.find<GlobalSettingsProvider>();

    return Obx(() {
      if (settings.globalShowAds.value) return const SizedBox.shrink();
      return Container(
        margin: const EdgeInsets.only(left: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: _gold.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _gold.withValues(alpha: 0.45)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.workspace_premium, size: 12, color: _gold),
            SizedBox(width: 3),
            Text(
              'VIP',
              style: TextStyle(
                color: _gold,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      );
    });
  }
}
