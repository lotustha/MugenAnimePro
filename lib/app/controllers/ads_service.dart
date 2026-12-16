import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/ad_free_window.dart';

import 'billing_service.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/admob_ads_controller.dart';
import 'package:suraj_anime/app/data/adblock/ad_failure.dart';
import 'package:suraj_anime/app/data/adblock/adblock_service.dart';
import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/app/data/adblock/unlock_fallback.dart';
import 'package:suraj_anime/app/views/views/ads_blocked_dialog.dart';
import 'package:suraj_anime/app/views/views/house_promo_view.dart';
import 'package:suraj_anime/app/views/views/promo_actions.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart';

export 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart'
    show UnlockChoice;

/// Unified ad service backed by AdMob. When `showAds` is false, rewarded
/// returns true so callers proceed without an ad.
class AdsService extends GetxService {
  AdsService({this.debugStartSdk});

  /// Test seam, handed to [AdmobAdsController.debugStartSdk].
  @visibleForTesting
  final Future<void> Function()? debugStartSdk;

  ServerConfig? _config;
  AdmobAdsController? _admob;

  /// Global kill switch, from the Firestore `mugenPro/appConfig` doc cached in
  /// GetStorage. Applies to everyone; snapshotted once in [onInit].
  bool get _adsAllowedGlobally => _config?.showAds ?? true;

  /// Per-user pro flag, set from `GET /user` (the server derives it from
  /// `proUntil`, so a verified VIP purchase flips it). Read live rather than
  /// snapshotted so a purchase takes effect without an app restart.
  bool get _isProUser =>
      Get.isRegistered<GlobalSettingsProvider>() &&
      Get.find<GlobalSettingsProvider>().globalShowAds.value == false;

  bool get _showAds => _adsAllowedGlobally && !_isProUser;

  /// Whether ads are enabled for this user (false = pro / ad-free). Call sites
  /// that render their own opt-in UI use this to skip the prompt for pro users.
  bool get adsEnabled => _showAds;

  // ── The 45-minute ad-free window ────────────────────────────────────────

  static const _kAdFreeUntilKey = 'adFreeUntil';

  /// When the current ad-free window ends, or null when there is none.
  ///
  /// Reactive: the episode list's padlocks and the countdown chip watch it, so
  /// they have to change the moment a window is granted or lapses.
  final adFreeUntil = Rxn<DateTime>();

  Timer? _adFreeExpiry;

  /// Whether a rewarded video has bought the current moment.
  ///
  /// Episodes and chapters ask this first. Downloads do NOT: a download costs
  /// one rewarded video inside the window too; only VIP ([adsEnabled] false)
  /// skips it. It is deliberately independent of [adsEnabled]: a pro user is
  /// ad-free by subscription and never needs a window.
  bool get adFreeNow => adFreeWindowActive(adFreeUntil.value, DateTime.now());

  /// What is left of the window, for the countdown.
  Duration get adFreeRemainingNow =>
      adFreeRemaining(adFreeUntil.value, DateTime.now());

  /// Starts (or restarts) the 45 minutes. Called wherever a rewarded video is
  /// actually earned.
  void grantAdFreeWindow() {
    _setAdFreeUntil(grantedWindowEnd(DateTime.now()));
  }

  void _setAdFreeUntil(DateTime? until) {
    adFreeUntil.value = until;
    _adFreeExpiry?.cancel();
    if (until == null) {
      GetStorage().remove(_kAdFreeUntilKey);
      return;
    }
    GetStorage().write(_kAdFreeUntilKey, until.toIso8601String());
    // Flip back on time rather than waiting for the next read: the padlocks
    // and the chip are watching, and a window that visually never ends is
    // worse than one that ends a second early.
    final left = until.difference(DateTime.now());
    if (!left.isNegative) {
      _adFreeExpiry = Timer(left, () => adFreeUntil.refresh());
    }
  }

  void _restoreAdFreeWindow() {
    final raw = GetStorage().read(_kAdFreeUntilKey);
    if (raw is! String) return;
    final parsed = DateTime.tryParse(raw);
    // sanitized: the value survives a restart, so a moved device clock must
    // not be able to hand out a window we never granted.
    _setAdFreeUntil(sanitizedWindowEnd(parsed, DateTime.now()));
  }

  /// Follows the per-user pro flag, to warm the SDK up for a viewer who
  /// starts being shown ads while the app is open.
  Worker? _proWatch;

  @override
  void onClose() {
    _adFreeExpiry?.cancel();
    _proWatch?.dispose();
    super.onClose();
  }

  /// When the last full-screen ad -- rewarded or interstitial -- was shown.
  DateTime? _lastFullScreenAd;

  /// How close together two full-screen ads may appear.
  ///
  /// A viewer who has just sat through a rewarded video to unlock an episode
  /// must not then be handed an interstitial: they paid for that episode with
  /// their attention already. Back-to-back full-screen ads are also exactly
  /// what AdMob's own guidance warns about, and they are the kind of thing an
  /// app gets pulled for.
  ///
  /// A single cooldown across BOTH formats, deliberately. The two are shown
  /// from different call sites that cannot see each other, so anything tracked
  /// per-format would let the pair through.
  static const _fullScreenAdCooldown = Duration(seconds: 90);

  bool get _inAdCooldown {
    final last = _lastFullScreenAd;
    if (last == null) return false;
    return DateTime.now().difference(last) < _fullScreenAdCooldown;
  }

  @override
  void onInit() {
    super.onInit();
    _restoreAdFreeWindow();
    final raw = GetStorage().read('serverConfig');
    if (raw != null) {
      _config = ServerConfig.fromJson(Map<String, dynamic>.from(raw));
    }

    // Keyed on the global switch, NOT on _showAds: a user who is pro at launch
    // would otherwise hold a null controller for the whole session, so ads
    // would never come back if their subscription lapsed mid-session. Whether
    // an ad is actually *shown* stays gated on _showAds below.
    if (!_adsAllowedGlobally) return;

    _admob = AdmobAdsController(
      interstitialAdUnitId:
          _config?.noonMLAdmobInterstitialID.isNotEmpty == true
              ? _config!.noonMLAdmobInterstitialID
              // Kiro's own units (AdMob app ~6775126365), not NooN's.
              : 'ca-app-pub-1368455939381864/2936642060',
      rewardedAdUnitId: _config?.noonMLAdmobRewardID.isNotEmpty == true
          ? _config!.noonMLAdmobRewardID
          : 'ca-app-pub-1368455939381864/7154575322',
      // A VIP is shown no ad, so a launch must not cost them the SDK start
      // and two preloaded ads. NOT the 45-minute window: that viewer needs
      // a rewarded video the moment it lapses.
      shouldWarmUp: () => _showAds,
      debugStartSdk: debugStartSdk,
      // Ad-health telemetry: queued and sent later, never on this path.
      onAdEvent: (format, result, {code, domain, message}) {
        if (!Get.isRegistered<AdblockService>()) return;
        Get.find<AdblockService>().recordAdEvent(AdEventRecord(
          format: format,
          result: result,
          errorCode: code,
          errorDomain: domain,
          errorMessage: message,
        ));
      },
    );
    _admob!.onInit();

    // The other half of skipping the warm-up for a VIP: when they stop being
    // one mid-session (the subscription lapses, the account signs out) the
    // SDK starts then, not in front of the first ad they are asked to watch.
    if (Get.isRegistered<GlobalSettingsProvider>()) {
      _proWatch = ever<bool>(
        Get.find<GlobalSettingsProvider>().globalShowAds,
        (show) {
          if (show) _admob?.warmUp();
        },
      );
    }
  }

  /// Shows an interstitial, unless one full-screen ad has just been shown.
  ///
  /// Silently does nothing during the cooldown. An interstitial is incidental
  /// -- nothing is gated on it -- so skipping one is free, where showing it on
  /// the heels of a rewarded video is not.
  Future<void> showInterstitialAd() async {
    if (!_showAds) return;
    // Offline (no network, or offline mode on) nobody is shown an ad: the
    // viewer is watching what they saved, and there is nothing to load.
    if (OfflineModeService.shellOffline || OfflineModeService.noNetwork) {
      return;
    }
    // The window is ad-free, not merely gate-free. Someone who just watched a
    // video to buy 45 minutes must not be handed an interstitial inside them.
    if (adFreeNow) return;
    if (_inAdCooldown) return;
    if (_admob?.showInterstitialAd() == true) {
      _lastFullScreenAd = DateTime.now();
    }
  }

  /// Returns:
  ///   `true`  — user earned the reward (caller may unlock).
  ///   `false` — user declined the opt-in, or dismissed/skipped a shown ad
  ///            (caller should keep gated).
  ///   `null`  — no ad was shown (no inventory). Callers that want to be
  ///            lenient when ads are unavailable can treat this as "unlock
  ///            for free".
  /// When `showAds` is false, returns `true` so callers proceed without ad.
  ///
  /// [optIn]: when true (default), an explicit "Watch a short video?" prompt is
  /// shown first, as required by AdMob's rewarded-ads User Choice policy. If the
  /// user declines, no ad is loaded and `false` is returned. Callers that render
  /// their own opt-in UI should pass `optIn: false`.
  /// Test builds only, never a store build:
  /// `--dart-define=FORCE_AD_FAILURE=blocked` (or `nofill`) makes every
  /// rewarded ad "fail" without asking AdMob at all, so the "Ads are blocked"
  /// screen and the promo can be checked on a phone without a real ad being
  /// requested, shown or watched. Empty (off) by default.
  static const forcedAdFailure = String.fromEnvironment('FORCE_AD_FAILURE');

  Future<bool?> showRewardedAd({
    bool optIn = true,
    String title = 'Watch a short video?',
    String message =
        'Watch a short video ad to continue. You can cancel anytime.',
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
  }) async {
    if (!_showAds) return true;
    if (optIn) {
      final agreed = await showRewardedOptIn(
        title: title,
        message: message,
        posterUrl: posterUrl,
        animeTitle: animeTitle,
        episodeLabel: episodeLabel,
      );
      if (agreed != true) return false;
    }
    if (forcedAdFailure.isNotEmpty) return null;
    final result = await _admob?.showRewardedAd();
    // Only a shown ad starts the cooldown. `null` means there was no
    // inventory, so nothing was put in front of anyone.
    if (result != null) _lastFullScreenAd = DateTime.now();
    return result;
  }

  /// Shows the AdMob-compliant rewarded opt-in dialog. Returns `true` if the
  /// user chose to watch, `false`/`null` otherwise. Exposed so call sites with
  /// their own loading UI can gate the ad on an explicit choice.
  ///
  /// [posterUrl], [animeTitle] and [episodeLabel] render an optional header so
  /// the user can see exactly what they are unlocking.
  Future<bool?> showRewardedOptIn({
    String title = 'Watch a short video?',
    String message =
        'Watch a short video ad to continue. You can cancel anytime.',
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
  }) {
    return Get.dialog<bool>(
      RewardedOptInDialog(
        title: title,
        message: message,
        posterUrl: posterUrl,
        animeTitle: animeTitle,
        episodeLabel: episodeLabel,
      ),
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
    );
  }

  /// Whether VIP can actually be bought on this device.
  ///
  /// False on a device with no usable Play Store -- a custom ROM, a disabled or
  /// out-of-date Play Store, or a device without Play certification. Those
  /// viewers keep the ad path, which needs nothing from Play; what they must
  /// not be shown is a purchase route that dead-ends in Play's own error.
  ///
  /// Reads the observable rather than awaiting: by the time a dialog is being
  /// raised the probe has long since answered, and a dialog must not wait.
  ///
  /// Callers may override it with the `vipAvailable` argument; the default is
  /// this live answer.
  bool get vipPurchasable =>
      Get.isRegistered<BillingService>() &&
      Get.find<BillingService>().storeAvailable.value;

  /// Offers the two ways to unlock an episode: watch a rewarded ad, or go VIP.
  /// Backing out (barrier tap / back button) returns [UnlockChoice.dismissed].
  Future<UnlockChoice> showUnlockChoice({
    String title = 'Watch ad-free for 45 minutes',
    String? message,
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
    bool? vipAvailable,
  }) async {
    final vip = vipAvailable ?? vipPurchasable;
    final choice = await Get.dialog<UnlockChoice>(
      RewardedOptInDialog(
        title: title,
        // The copy follows the buttons. Promising "or go VIP" beside no VIP
        // button reads as the button having failed to load.
        message: message ??
            (vip
                ? 'Watch one short video and every episode is unlocked for '
                    '45 minutes, with no more ads. Or go VIP for no ads ever.'
                : 'Watch one short video and every episode is unlocked for '
                    '45 minutes, with no more ads.'),
        posterUrl: posterUrl,
        animeTitle: animeTitle,
        episodeLabel: episodeLabel,
        // Choice layout either way -- the caller awaits an UnlockChoice.
        showVipOption: true,
        // Offering a route to a checkout that cannot open is worse than not
        // offering it: the viewer taps VIP, meets Play's error, and comes back
        // believing the app is broken rather than that this device has no Play.
        offerVip: vip,
      ),
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
    );
    return choice ?? UnlockChoice.dismissed;
  }

  /// Shown when no rewarded ad could be fetched. Routed by why
  /// (ADBLOCK_API.md):
  /// - blocked (a filtering Private DNS, a network error while online): the
  ///   "Ads are blocked" screen, with the DNS advice, Open settings, a promo
  ///   in place of the ad (when the server enables it for this app), VIP and
  ///   Retry;
  /// - no fill: the promo straight away, then VIP or Retry;
  /// - anything else, or nothing known: the old Retry / VIP choice.
  ///
  /// A finished promo answers [UnlockChoice.promoEarned], which every caller
  /// pays exactly as an earned rewarded ad. Never unlocks for free.
  Future<UnlockChoice> showAdUnavailable({
    String title = 'Unable to load ads',
    String? message,
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
    bool? vipAvailable,
  }) async {
    final vip = vipAvailable ?? vipPurchasable;
    final adblock =
        Get.isRegistered<AdblockService>() ? Get.find<AdblockService>() : null;
    final admob = _admob;
    // Never while AdMob is still fetching one: a promo must not stand in for
    // an ad that may yet arrive.
    var route = AdFailureRoute.plain;
    if (forcedAdFailure.isNotEmpty && adblock != null) {
      route = forcedAdFailure == 'nofill'
          ? AdFailureRoute.houseFirst
          : AdFailureRoute.blockedScreen;
    } else if (adblock != null && admob != null) {
      // A backoff retry may be in flight: give it a moment to settle.
      for (var i = 0; i < 12 && admob.rewardedLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      // It found one after all: Retry shows it at once.
      if (admob.hasRewardedAd) return UnlockChoice.retry;
      if (!admob.rewardedLoading) {
        route =
            routeAdFailure(await adblock.classify(admob.lastRewardedFailure));
      }
    }
    if (route == AdFailureRoute.plain) {
      return _plainAdUnavailable(
        title: title,
        message: message,
        posterUrl: posterUrl,
        animeTitle: animeTitle,
        episodeLabel: episodeLabel,
        vip: vip,
      );
    }
    final svc = adblock!;
    // Hindi when the app or the phone speaks it.
    final lang = Get.locale?.languageCode == 'hi' ||
            Get.deviceLocale?.languageCode == 'hi'
        ? 'hi'
        : 'en';
    final texts = svc.config.value.textsFor(lang);
    return runUnlockFallback(
      route: route,
      creative: svc.fallbackCreative(),
      showScreen: ({required dnsAdvice, required creative, required autoPromo}) async {
        final c = await Get.dialog<BlockedChoice>(
          AdsBlockedDialog(
            texts: texts,
            dnsAdvice: dnsAdvice,
            creative: creative,
            autoPromo: autoPromo,
            offerVip: vip,
            hindi: lang == 'hi',
          ),
          barrierDismissible: true,
          barrierColor: Colors.black.withValues(alpha: 0.72),
        );
        return c ?? BlockedChoice.dismissed;
      },
      playPromo: (creative) => _playPromo(svc, creative),
    );
  }

  Future<bool> _playPromo(AdblockService svc, HouseCreative creative) async {
    final ctx = Get.overlayContext ?? Get.context;
    if (ctx == null || !ctx.mounted) return false;
    return showHousePromo(
      ctx,
      creative: creative,
      seconds: svc.fallbackSeconds,
      onEvent: (type) => svc.houseEvent(creative, type),
      onCta: () => runPromoAction(creative),
    );
  }

  /// The choice offered before the ad-blocker response: Retry or VIP.
  Future<UnlockChoice> _plainAdUnavailable({
    required String title,
    String? message,
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
    required bool vip,
  }) async {
    final choice = await Get.dialog<UnlockChoice>(
      RewardedOptInDialog(
        title: title,
        message: message ??
            'We could not load an ad. This usually means an ad blocker or a '
                'private DNS is filtering them. Try again'
                '${vip ? ', or go VIP to watch with no ads at all.' : '.'}',
        posterUrl: posterUrl,
        animeTitle: animeTitle,
        episodeLabel: episodeLabel,
        showVipOption: true,
        offerVip: vip,
        primaryLabel: 'Retry',
        primaryChoice: UnlockChoice.retry,
        primaryIcon: Icons.refresh_rounded,
      ),
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
    );
    return choice ?? UnlockChoice.dismissed;
  }
}
