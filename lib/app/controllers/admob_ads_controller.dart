import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:suraj_anime/app/data/adblock/ad_failure.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart'
    show routeHoldsPlaybackWakelock;
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/utils/lenient_ad_errors.dart';
import 'package:suraj_anime/app/utils/wakelock_policy.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_session.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class AdmobAdsController extends GetxController {
  final String interstitialAdUnitId;
  final String rewardedAdUnitId;

  AdmobAdsController({
    required this.interstitialAdUnitId,
    required this.rewardedAdUnitId,
    this.shouldWarmUp = _always,
    this.debugStartSdk,
    this.onAdEvent,
  });

  /// Every load, show, reward and failure, for the ad-health telemetry
  /// (`AdblockService.recordAdEvent`). Must return at once.
  final void Function(String format, String result,
      {int? code, String? domain, String? message})? onAdEvent;

  void _event(String format, String result, [AdError? error]) {
    try {
      onAdEvent?.call(format, result,
          code: error?.code, domain: error?.domain, message: error?.message);
    } catch (_) {}
  }

  /// Why the last rewarded load failed, or null once one has loaded. Kept
  /// while a backoff retry is in flight, so the unlock path can still tell a
  /// blocked ad from no fill.
  AdLoadFailure? get lastRewardedFailure => _lastRewardedFailure;
  AdLoadFailure? _lastRewardedFailure;
  bool _rewardedLoading = false;

  /// Whether a rewarded ad is being fetched right now. A promo is never
  /// shown while one is.
  bool get rewardedLoading => _rewardedLoading;

  /// Whether a rewarded ad is loaded and waiting to be shown.
  bool get hasRewardedAd => _rewardedAd != null;

  static bool _always() => true;

  /// Whether the launch warm-up should start the SDK: false for a viewer who
  /// will not be shown an ad (a VIP), who would otherwise pay for the SDK
  /// start and two preloaded ads on every launch.
  final bool Function() shouldWarmUp;

  /// Test seam: stands in for `MobileAds.instance.initialize()`, and lets the
  /// controller run off Android.
  @visibleForTesting
  final Future<void> Function()? debugStartSdk;

  InterstitialAd? _interstitialAd;
  RewardedAd? _rewardedAd;

  /// Guards ad loads: the SDK rejects `load()` before `initialize()` resolves.
  bool _ready = false;

  /// Completes with whether SDK init succeeded. Held so concurrent callers share
  /// one initialize() call and so a failed init is remembered rather than
  /// retried forever.
  Completer<bool>? _init;

  Timer? _interstitialRetry;
  Timer? _rewardedRetry;
  int _interstitialAttempt = 0;
  int _rewardedAttempt = 0;

  /// A cold start can fail simply because the ads SDK reaches for a WebView
  /// before Android has finished bringing one up — observed on first launch
  /// after install as "Unable to obtain a JavascriptEngine". Previously a failed
  /// load left the slot empty with no retry, so interstitials stayed
  /// unavailable for the rest of the session.
  static const _maxLoadAttempts = 4;

  bool get _unsupported =>
      debugStartSdk == null && (kIsWeb || !Platform.isAndroid);

  Timer? _warmup;

  @override
  void onInit() {
    super.onInit();
    if (_unsupported) return;

    // Warmed up AFTER the app is on screen, never during the splash.
    //
    // MobileAds.initialize() returns a Future, but the work behind it is not
    // ours to schedule: loading the ads dynamite module, fetching app settings,
    // starting ExoPlayerAdapter and building the rewarded ad's WebView all run
    // on the Android main thread. Measured on a mid-range phone that cost two
    // stalls of 55 and 119 skipped frames -- around three seconds of frozen
    // splash -- and Play vitals carries the same thing as an ANR against
    // gms.policy_ads_fdr_dynamite, reported as "the main thread was busy doing
    // a Binder call that was potentially slow".
    //
    // Both ad paths call _ensureInitialized() themselves, so this is only a
    // warm-up: dropping it entirely would still work, at the cost of putting
    // the whole SDK start in front of the first rewarded ad -- which is what
    // gates an episode unlock. Deferring keeps ads ready without spending the
    // one moment the user is watching an animation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _warmup = Timer(const Duration(seconds: 4), () {
        _warmupDue = true;
        // Asked now and not in onInit: the /user answer that says who is VIP
        // can land in these four seconds. A VIP is shown no ad, so the SDK
        // start and its two preloaded ads would be all cost.
        if (shouldWarmUp()) _ensureInitialized();
      });
    });
  }

  /// The launch warm-up's four seconds are over.
  bool _warmupDue = false;

  /// Starts the SDK and its preloads if nothing has yet: for a viewer who
  /// starts being shown ads while the app is open (a VIP that lapsed, a
  /// sign-out), so the first gate they reach does not wait for a cold SDK.
  /// Idempotent.
  ///
  /// Before the launch warm-up is due it does nothing: the timer asks
  /// [shouldWarmUp] itself, and the splash must not pay for the SDK.
  void warmUp() {
    if (_unsupported || !_warmupDue) return;
    _ensureInitialized();
  }

  @override
  void onClose() {
    _warmup?.cancel();
    _interstitialRetry?.cancel();
    _rewardedRetry?.cancel();
    _interstitialAd?.dispose();
    _rewardedAd?.dispose();
    super.onClose();
  }

  /// Idempotent. Resolves false when the SDK could not start, so callers can
  /// give up instead of waiting on an ad that can never load.
  Future<bool> _ensureInitialized() {
    final pending = _init;
    if (pending != null) return pending.future;

    final completer = _init = Completer<bool>();
    useLenientAdErrors();
    // Device testing only: `--dart-define=ADMOB_TEST_DEVICE=<id>` (the id the
    // SDK logs) gets Google's test ads on that phone, so a test run never
    // counts against the real ad account. Empty in every store build.
    const testDevice = String.fromEnvironment('ADMOB_TEST_DEVICE');
    if (testDevice.isNotEmpty && debugStartSdk == null) {
      MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(testDeviceIds: const [testDevice]));
    }
    final Future<void> started =
        debugStartSdk?.call() ?? MobileAds.instance.initialize();
    started.then(
      (_) {
        _ready = true;
        completer.complete(true);
        _loadInterstitial();
        _loadRewarded();
      },
      // This was a bare .then(): a rejected initialize() threw an unhandled
      // exception AND left the controller permanently unable to load, with
      // every later rewarded request silently burning its full 10s timeout.
      onError: (Object error) {
        debugPrint('AdMob SDK init failed: $error');
        completer.complete(false);
      },
    );
    return completer.future;
  }

  /// 2s, 4s, 8s … — long enough for a transient WebView/network problem to
  /// clear without hammering the SDK.
  Duration _backoff(int attempt) => Duration(seconds: 1 << attempt);

  void _loadInterstitial() {
    if (!_ready) return;
    _interstitialRetry?.cancel();
    InterstitialAd.load(
      adUnitId: interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          _interstitialAttempt = 0;
          _event('interstitial', 'loaded');
        },
        onAdFailedToLoad: (error) {
          _interstitialAd = null;
          _event('interstitial', 'failed', error);
          debugPrint('AdMob interstitial load failed: $error');
          if (++_interstitialAttempt < _maxLoadAttempts) {
            _interstitialRetry =
                Timer(_backoff(_interstitialAttempt), _loadInterstitial);
          }
        },
      ),
    );
  }

  void _loadRewarded() {
    if (!_ready) return;
    _rewardedRetry?.cancel();
    _rewardedLoading = true;
    RewardedAd.load(
      adUnitId: rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _rewardedAd = ad;
          _rewardedAttempt = 0;
          _rewardedLoading = false;
          _lastRewardedFailure = null;
          _event('rewarded', 'loaded');
        },
        onAdFailedToLoad: (error) {
          _rewardedAd = null;
          _rewardedLoading = false;
          _lastRewardedFailure = AdLoadFailure(
              code: error.code, domain: error.domain, message: error.message);
          _event('rewarded', 'failed', error);
          debugPrint('AdMob rewarded load failed: $error');
          if (++_rewardedAttempt < _maxLoadAttempts) {
            _rewardedRetry = Timer(_backoff(_rewardedAttempt), _loadRewarded);
          }
        },
      ),
    );
  }

  /// Returns `true` if an ad was shown, `false` if no ad was loaded.
  bool showInterstitialAd() {
    if (_unsupported) return false;
    if (_interstitialAd == null) {
      // Kicks init if it hasn't happened; the init callback loads the ad, so a
      // later call finds one ready.
      _ready ? _loadInterstitial() : _ensureInitialized();
      return false;
    }
    final ad = _interstitialAd!;
    _interstitialAd = null;
    _loadInterstitial();

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _event('interstitial', 'shown'),
      onAdDismissedFullScreenContent: (ad) => ad.dispose(),
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _event('interstitial', 'show_failed', error);
        debugPrint('AdMob interstitial failed to show: $error');
      },
    );
    ad.show();
    return true;
  }

  /// Gives up the wakelock taken for the ad, unless a player page is open:
  /// on top, as the watch page is under its unlock ad, or under another page
  /// (a watch page's controller is registered for as long as its page is).
  /// A player page asks for the lock once, when it opens; switching it off
  /// here left the episode that followed free to dim and sleep.
  @visibleForTesting
  void releaseAdWakelock() {
    final playerOpen = routeHoldsPlaybackWakelock(Get.currentRoute) ||
        Get.isRegistered<WatchAnimeController>();
    if (!shouldReleaseWakelockAfterAd(playerOpen: playerOpen)) return;
    WakelockPlus.disable();
  }

  /// Returns:
  ///   `true`  — user earned the reward
  ///   `false` — user dismissed the ad or it failed mid-show
  ///   `null`  — no inventory (callers may try a fallback provider)
  Future<bool?> showRewardedAd() async {
    if (_unsupported) return null;

    if (_rewardedAd == null) {
      // Give up straight away if the SDK cannot start, instead of polling for
      // 10s on every single unlock attempt.
      if (!await _ensureInitialized()) return null;
      if (_rewardedAd == null) {
        _loadRewarded();
        for (int i = 0; i < 20 && _rewardedAd == null; i++) {
          await Future.delayed(const Duration(milliseconds: 500));
        }
      }
    }

    if (_rewardedAd == null) {
      debugPrint('AdMob rewarded ad not available');
      return null;
    }

    final ad = _rewardedAd!;
    _rewardedAd = null;
    _loadRewarded();

    // Answers when the ad is off the screen, not when the reward is earned.
    final session = RewardedAdSession();
    WakelockPlus.enable();

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _event('rewarded', 'shown'),
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        releaseAdWakelock();
        session.closed();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        releaseAdWakelock();
        _event('rewarded', 'show_failed', error);
        debugPrint('AdMob rewarded failed to show: $error');
        session.closed();
      },
    );

    try {
      await ad.show(
        onUserEarnedReward: (_, __) {
          _event('rewarded', 'earned');
          session.earned();
        },
      );
    } catch (error) {
      // Without this the wakelock stays on and the caller awaits a result
      // that nothing will ever give — the episode-unlock flow would hang.
      debugPrint('AdMob rewarded show threw: $error');
      ad.dispose();
      releaseAdWakelock();
      session.closed();
    }

    final paid = await session.result;
    // Already done when the ad said it closed; not when it never did.
    releaseAdWakelock();
    return paid;
  }
}
