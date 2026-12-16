import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../data/api_service_provider.dart';
import '../data/storage_service_provider.dart';

/// One VIP subscription tier. [fallbackPrice] is shown only until Google Play
/// answers with the buyer's localized price.
class VipTier {
  final String id;
  final String label;
  final String fallbackPrice;
  final String? badge;
  const VipTier(this.id, this.label, this.fallbackPrice, {this.badge});
}

/// Product ids must match Play Console EXACTLY (and the server's tier map in
/// hindianime index.php verifyVipPurchase).
///
/// The weekly plan comes first: it is the cheapest way past a blocked ad
/// (ADBLOCK_API.md section 3), and [BillingService.vipTeaser]'s "from" quotes
/// the first tier. It is bought, verified and restored exactly like the
/// monthly plan; the server's proUntil is Play's own expiry, so a week grants
/// a week, and the 6-hour auto-restore picks up each renewal.
const List<VipTier> kVipTiers = [
  VipTier('mugen_vip_1w', '1 Week', r'$1.49', badge: 'Try for a week'),
  VipTier('mugen_vip_1m', '1 Month', r'$2.99'),
  VipTier('mugen_vip_3m', '3 Months', r'$8.99', badge: 'Popular'),
  VipTier('mugen_vip_12m', '1 Year', r'$29.99', badge: 'Best value'),
];

/// Copy for VIP entry points outside the VIP page.
///
/// [entryPrice] must be Google Play's own price string for the entry tier, or
/// null when the store hasn't answered. Play's price is already localized to
/// the buyer's country, whereas [VipTier.fallbackPrice] is USD reference copy —
/// quoting the fallback here would promise "from $2.99" to an Indian buyer who
/// will actually be charged in rupees, and could never track Play Console.
///
/// Free of plugin state so it is directly testable.
String vipTeaserFor(String? entryPrice) {
  const base = 'Every episode unlocked, no ads';
  return entryPrice == null ? base : '$base — from $entryPrice';
}

/// Whether a purchase may be acknowledged to Google Play.
///
/// Acknowledging says "delivered — keep the money". Google auto-refunds any
/// purchase left unacknowledged for 3 days, and that refund is the buyer's
/// only protection when we charged them but granted nothing (for example while
/// play-service-account.json is missing and /user/verifyPurchase answers
/// billing_unconfigured). So we acknowledge only once the server actually
/// extended proUntil.
///
/// The cost of this choice: a purchase made during a transient server outage
/// is left pending and, if it never verifies within 3 days, refunded. The
/// purchase stream re-delivers pending purchases on later launches, so a short
/// outage self-heals on the next open or via Restore.
bool shouldAcknowledgePurchase({
  required bool verified,
  required bool pending,
}) =>
    verified && pending;

/// How long to wait between unprompted restores. Each one costs a Play
/// Developer API call on our server, but a renewal has to be noticed within
/// hours — the entitlement is only a day past its old expiry at that point.
const Duration kVipAutoRestoreInterval = Duration(hours: 6);

/// Whether the app should re-verify the active subscription by itself.
///
/// Android hands a *renewed* subscription to the app only through
/// `restorePurchases()` — `purchaseStream` fires for new purchase events, not
/// for a renewal that happened while the app was closed — and there is no RTDN
/// webhook. Restore used to be a button and nothing else, so the server's
/// `proUntil` stayed frozen at the first period's expiry and a monthly
/// subscriber started seeing ads on day ~31 while Play kept charging them.
///
/// Free of plugin state so it is directly testable.
bool shouldAutoRestoreVip({
  required DateTime? lastRestoreAt,
  required DateTime now,
  required bool signedIn,
  required bool storeAvailable,
}) {
  // Verify needs a uid to attach the entitlement to, and a failure would raise
  // a "sign in first" message the user never asked for.
  if (!signedIn || !storeAvailable) return false;
  if (lastRestoreAt == null) return true;
  // A timestamp in the future means the device clock moved; ignore it rather
  // than locking the subscriber out of renewals until it catches up.
  if (lastRestoreAt.isAfter(now)) return true;
  return now.difference(lastRestoreAt) >= kVipAutoRestoreInterval;
}

/// Play Billing for VIP. A verified purchase makes the SERVER extend the
/// account's proUntil (see /user/verifyPurchase); the app then re-pulls the
/// user, which flips showAds off — and ad-free IS the VIP entitlement (the
/// episode gate and reward prompts already skip pro users). Nothing here
/// grants anything client-side.
class BillingService extends GetxService with WidgetsBindingObserver {
  final InAppPurchase _iap = InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  StreamSubscription<User?>? _authSub;
  final _storage = GetStorage();

  static const _lastAutoRestoreKey = 'vipLastAutoRestoreAt';

  final storeAvailable = false.obs;

  /// Resolves once Play has answered whether it can serve this device at all.
  ///
  /// A Future as well as the observable above because the answer is needed by
  /// callers that run at startup, before the probe has returned -- the update
  /// check races this service and would otherwise read the `false` it is
  /// initialised with and decide Play is missing on every launch.
  final _playReady = Completer<bool>();
  Future<bool> get playReady => _playReady.future;

  void _resolvePlay(bool available) {
    storeAvailable.value = available;
    if (!_playReady.isCompleted) _playReady.complete(available);
  }

  final products = <String, ProductDetails>{}.obs;

  /// True while a buy/restore is in flight — the VIP page disables buttons.
  final busy = false.obs;

  /// One-shot user-facing message (success or failure); the VIP page listens
  /// and shows it as a snackbar.
  final lastMessage = RxnString();

  /// ISO date the server confirmed VIP until (after a successful verify).
  final vipUntil = RxnString();

  Timer? _restoreTimeout;

  /// While true, billing outcomes are not surfaced to the user: this round was
  /// the app's own idea, not theirs.
  bool _silent = false;
  Timer? _silenceTimer;
  bool _autoRestoreInFlight = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A subscription can renew while the app sits in the background for days.
    if (state == AppLifecycleState.resumed) autoRestore();
  }

  Future<void> _init() async {
    _sub = _iap.purchaseStream.listen(_onPurchases, onError: (Object e) {
      busy.value = false;
      _note('Purchase failed. Please try again.');
      _endSilence();
    });
    try {
      _resolvePlay(await _iap.isAvailable());
      if (!storeAvailable.value) {
        debugPrint('[billing] store unavailable — no Play services / not '
            'signed in / app not installed by Play');
        return;
      }

      // Registered before the product query so a query failure can't cost a
      // subscriber their renewal check. authStateChanges() emits the current
      // user immediately, so an already-signed-in VIP re-verifies right here.
      _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user != null) autoRestore();
      });

      final resp =
          await _iap.queryProductDetails(kVipTiers.map((t) => t.id).toSet());
      for (final p in resp.productDetails) {
        products[p.id] = p;
      }
      products.refresh();

      // Without this, "the prices are all greyed out" is undiagnosable: the
      // usual causes (id typo, base plan left inactive, debug-signed build
      // Play won't serve) all look identical on screen.
      if (resp.error != null) {
        debugPrint('[billing] query error: ${resp.error!.code} '
            '${resp.error!.message}');
      }
      if (resp.notFoundIDs.isNotEmpty) {
        debugPrint('[billing] NOT FOUND: ${resp.notFoundIDs.join(", ")} — '
            'check the id matches Play Console exactly and its base plan is '
            'ACTIVE');
      }
      debugPrint('[billing] loaded ${products.length}/${kVipTiers.length} '
          'products: ${products.values.map((p) => "${p.id}=${p.price}").join(", ")}');
    } catch (e) {
      // Store unreachable — tiers render with reference prices, buy disabled.
      debugPrint('[billing] query threw: $e');
      // A throw before isAvailable() answered would otherwise leave everyone
      // waiting on playReady forever.
      if (!_playReady.isCompleted) _resolvePlay(false);
    }
  }

  /// Localized Play price when known, else the tier's reference price.
  String priceOf(VipTier tier) =>
      products[tier.id]?.price ?? tier.fallbackPrice;

  /// Subtitle for VIP entry points outside the VIP page itself.
  ///
  /// "from" means the entry tier — the first, cheapest rung of the ladder.
  String get vipTeaser => vipTeaserFor(products[kVipTiers.first.id]?.price);

  bool canBuy(VipTier tier) =>
      storeAvailable.value && products.containsKey(tier.id) && !busy.value;

  Future<void> buy(VipTier tier) async {
    final pd = products[tier.id];
    if (pd == null || busy.value) {
      if (pd == null) {
        _note('This plan isn’t live on Google Play yet. Try again later.');
      }
      return;
    }
    busy.value = true;
    try {
      await _iap.buyNonConsumable(
          purchaseParam: PurchaseParam(productDetails: pd));
      // busy clears when the purchase stream delivers a terminal status.
    } catch (_) {
      busy.value = false;
      _note('Couldn’t start the purchase. Please try again.');
    }
  }

  /// Re-verifies the active subscription unprompted, so a renewal is picked up
  /// without the user ever knowing there was something to fix.
  ///
  /// Silent by design (see [_note]): the only visible effect is ads staying
  /// away when they should. Throttled by [kVipAutoRestoreInterval]; a manual
  /// [restore] is never blocked by it.
  Future<void> autoRestore() async {
    if (_autoRestoreInFlight || busy.value) return;

    final last = _storage.read(_lastAutoRestoreKey);
    if (!shouldAutoRestoreVip(
      lastRestoreAt: last is String ? DateTime.tryParse(last) : null,
      now: DateTime.now(),
      signedIn: FirebaseAuth.instance.currentUser != null,
      storeAvailable: storeAvailable.value,
    )) {
      return;
    }

    _autoRestoreInFlight = true;
    _beginSilence();
    // Stamped before the call, not after: a restore that throws must still
    // count against the throttle, or a failing store would be retried on
    // every single resume.
    _storage.write(_lastAutoRestoreKey, DateTime.now().toIso8601String());
    try {
      await _iap.restorePurchases();
    } catch (e) {
      debugPrint('[billing] silent restore failed: $e');
      _endSilence();
    } finally {
      _autoRestoreInFlight = false;
    }
  }

  /// Mutes user-facing messages until the purchase stream answers.
  ///
  /// Not a flag around the `await`: `restorePurchases()` returns before Play
  /// delivers anything, so the messages we need to swallow arrive later, in
  /// [_onPurchases].
  void _beginSilence() {
    _silent = true;
    _silenceTimer?.cancel();
    // With nothing to restore the stream never fires at all — don't stay muted
    // for the rest of the session.
    _silenceTimer = Timer(const Duration(seconds: 20), _endSilence);
  }

  void _endSilence() {
    _silenceTimer?.cancel();
    _silent = false;
  }

  /// Publishes a user-facing message unless this round was unprompted.
  void _note(String msg) {
    if (_silent) return;
    lastMessage.value = msg;
  }

  /// Re-runs verification for existing purchases (new device, renewal, or a
  /// purchase made while the server was unconfigured).
  Future<void> restore() async {
    if (busy.value) return;
    // The user asked this time, so they get to hear the outcome even if a
    // silent round is still in flight.
    _endSilence();
    busy.value = true;
    // Restore emits nothing at all when there's nothing to restore — don't
    // leave the page stuck on a spinner.
    _restoreTimeout = Timer(const Duration(seconds: 10), () {
      if (busy.value) {
        busy.value = false;
        _note('No purchases found to restore.');
      }
    });
    try {
      await _iap.restorePurchases();
    } catch (_) {
      busy.value = false;
      _note('Restore failed. Please try again.');
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _restoreTimeout?.cancel();
          final granted = await _verify(p);
          if (shouldAcknowledgePurchase(
              verified: granted, pending: p.pendingCompletePurchase)) {
            await _iap.completePurchase(p);
          }
          busy.value = false;
          break;
        case PurchaseStatus.error:
          busy.value = false;
          _note('Purchase failed: ${p.error?.message ?? 'unknown error'}');
          break;
        case PurchaseStatus.canceled:
          busy.value = false;
          break;
        case PurchaseStatus.pending:
          // Slow payment methods — keep busy; Play delivers a terminal
          // status later (possibly next launch, which re-verifies then).
          break;
      }
    }
    // Play has answered, so an unprompted round is over. A `pending` purchase
    // is the exception: its real outcome is still coming.
    if (!purchases.any((p) => p.status == PurchaseStatus.pending)) {
      _endSilence();
    }
  }

  /// Returns true only when the server actually granted the entitlement.
  Future<bool> _verify(PurchaseDetails p) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      _note('Sign in first, then tap Restore to activate your VIP.');
      return false;
    }
    final res = await Get.find<ApiServiceProvider>().verifyVipPurchase(
      uid: uid,
      productId: p.productID,
      purchaseToken: p.verificationData.serverVerificationData,
    );
    if (res['status'] == 'success') {
      vipUntil.value = res['proUntil']?.toString();
      _note('VIP active until ${vipUntil.value}. Enjoy!');
      // Server truth → showAds flips off → the whole app goes VIP.
      await Get.find<LocalStorageService>().loadMyDataFromServer();
      return true;
    }
    _note((res['message'] ??
            'Couldn’t verify the purchase — tap Restore in a minute.')
        .toString());
    return false;
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _restoreTimeout?.cancel();
    _silenceTimer?.cancel();
    _authSub?.cancel();
    _sub?.cancel();
    super.onClose();
  }
}
