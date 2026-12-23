import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';

/// Acknowledging a Play purchase tells Google "delivered, keep the money".
/// Google auto-refunds any purchase left unacknowledged for 3 days, and that
/// refund is the buyer's only protection when we charged them but failed to
/// grant anything — e.g. while play-service-account.json is missing and
/// /user/verifyPurchase answers billing_unconfigured.
///
/// The app used to acknowledge unconditionally, right after a failed verify,
/// which removed that protection: charged, subscribed, nothing unlocked, and
/// no automatic refund either.
void main() {
  test('acknowledges once the server granted the entitlement', () {
    expect(shouldAcknowledgePurchase(verified: true, pending: true), isTrue);
  });

  test('does NOT acknowledge when verification failed', () {
    expect(shouldAcknowledgePurchase(verified: false, pending: true), isFalse,
        reason: 'leaving it unacknowledged lets Google refund the buyer');
  });

  test('does not re-acknowledge a purchase Play already settled', () {
    expect(shouldAcknowledgePurchase(verified: true, pending: false), isFalse);
  });

  test('unverified and already settled stays untouched', () {
    expect(shouldAcknowledgePurchase(verified: false, pending: false), isFalse);
  });
}
