import 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart'
    show UnlockChoice;

import 'ad_failure.dart';
import 'promo_rules.dart';

/// What the "Ads are blocked" screen popped with. "Open settings" does not
/// pop: the screen stays for when the viewer comes back.
enum BlockedChoice { promo, retry, vip, dismissed }

/// The unlock path after a rewarded ad could not be shown, for a blocked or
/// unfilled ad (ADBLOCK_API.md, "Unlock-fallback rules"):
/// - blocked: the screen with the DNS advice; the promo is one of its buttons;
/// - no fill: no DNS advice, the promo straight away (the screen opens it as
///   soon as the creative arrives), then VIP or Retry.
///
/// [creative] is already in flight when this starts, so the screen is on
/// screen at once and its promo button appears when the creative lands.
/// [playPromo] answers true only when the countdown ran out: that, and only
/// that, is [UnlockChoice.promoEarned].
Future<UnlockChoice> runUnlockFallback({
  required AdFailureRoute route,
  required Future<HouseCreative?> creative,
  required Future<BlockedChoice> Function({
    required bool dnsAdvice,
    required Future<HouseCreative?> creative,
    required bool autoPromo,
  }) showScreen,
  required Future<bool> Function(HouseCreative creative) playPromo,
}) async {
  var autoPromo = route == AdFailureRoute.houseFirst;
  while (true) {
    final choice = await showScreen(
      dnsAdvice: route.showsDnsAdvice,
      creative: creative,
      autoPromo: autoPromo,
    );
    // The promo opens by itself once; after it is closed early the viewer
    // chooses.
    autoPromo = false;
    switch (choice) {
      case BlockedChoice.promo:
        final c = await creative;
        if (c == null) continue;
        if (await playPromo(c)) return UnlockChoice.promoEarned;
      case BlockedChoice.retry:
        return UnlockChoice.retry;
      case BlockedChoice.vip:
        return UnlockChoice.goVip;
      case BlockedChoice.dismissed:
        return UnlockChoice.dismissed;
    }
  }
}
