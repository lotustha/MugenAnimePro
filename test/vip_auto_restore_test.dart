import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';

/// Renewals have to be re-verified by the app, or VIP dies after one period.
///
/// The server sets `proUntil` from Play's `expiryTimeMillis` at verification
/// time — the end of the FIRST period only. On Android, Play hands a renewed
/// subscription to the app *only* through `InAppPurchase.restorePurchases()`:
/// `purchaseStream` fires for new purchase events, not for a renewal that
/// happened while the app was closed, and there is no RTDN webhook. Restore was
/// wired to a button and nothing else, so a `noon_vip_1m` subscriber went ad-free
/// for 30 days and then started seeing ads again while Play kept charging them.
///
/// So the app restores silently by itself — throttled, because each one costs a
/// Play Developer API call on our server.
void main() {
  final now = DateTime(2026, 8, 17, 12, 0);

  test('restores on the first launch that has a signed-in user', () {
    expect(
      shouldAutoRestoreVip(
          lastRestoreAt: null, now: now, signedIn: true, storeAvailable: true),
      isTrue,
    );
  });

  test('does not restore while signed out', () {
    expect(
      shouldAutoRestoreVip(
          lastRestoreAt: null, now: now, signedIn: false, storeAvailable: true),
      isFalse,
      reason: 'verify needs a uid to attach the entitlement to, and would only '
          'raise a "sign in first" message the user never asked for',
    );
  });

  test('does not restore when Play is unavailable', () {
    expect(
      shouldAutoRestoreVip(
          lastRestoreAt: null, now: now, signedIn: true, storeAvailable: false),
      isFalse,
    );
  });

  test('does not restore twice in the same few minutes', () {
    expect(
      shouldAutoRestoreVip(
        lastRestoreAt: now.subtract(const Duration(minutes: 30)),
        now: now,
        signedIn: true,
        storeAvailable: true,
      ),
      isFalse,
      reason: 'every resume would otherwise hit the Play Developer API',
    );
  });

  test('restores again once the throttle window has passed', () {
    expect(
      shouldAutoRestoreVip(
        lastRestoreAt: now.subtract(const Duration(hours: 7)),
        now: now,
        signedIn: true,
        storeAvailable: true,
      ),
      isTrue,
      reason: 'a renewal must be picked up within hours, not days',
    );
  });

  test('a clock that moved backwards does not block restores forever', () {
    expect(
      shouldAutoRestoreVip(
        lastRestoreAt: now.add(const Duration(days: 3)),
        now: now,
        signedIn: true,
        storeAvailable: true,
      ),
      isTrue,
      reason: 'a future timestamp means the device clock changed; ignore it '
          'rather than locking the subscriber out of renewals',
    );
  });
}
