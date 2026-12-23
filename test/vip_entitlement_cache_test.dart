import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';

/// A paying VIP must start every session ad-free, even before (or without) a
/// successful `GET /user`.
///
/// `globalShowAds` used to start at `true` on every cold start and only flip if
/// the /user sync answered. `loadShowAds()` existed but was never called, so the
/// persisted flag was write-only. Any launch where the sync couldn't run —
/// offline, server down, Firebase auth not restored yet — meant a subscriber got
/// the unlock dialog on episodes, and an
/// interstitial elsewhere, for the whole session.
///
/// The cache is keyed on the entitlement's own end date so it can never strand
/// an account ad-free forever: it expires locally exactly like the server's
/// `showAds` derivation does.
void main() {
  final today = DateTime(2026, 8, 17);

  test('nothing synced yet → ads on', () {
    expect(
      showAdsFromCache(cachedShowAds: null, proUntil: null, today: today),
      isTrue,
      reason: 'a fresh install must not be ad-free by default',
    );
  });

  test('last sync said ads on → ads on', () {
    expect(
      showAdsFromCache(cachedShowAds: true, proUntil: null, today: today),
      isTrue,
    );
  });

  test('VIP with an unexpired proUntil → ads off', () {
    expect(
      showAdsFromCache(
          cachedShowAds: false, proUntil: '2026-09-17', today: today),
      isFalse,
      reason: 'this is the whole point: offline cold start stays VIP',
    );
  });

  test('proUntil is inclusive of its last day', () {
    expect(
      showAdsFromCache(
          cachedShowAds: false, proUntil: '2026-08-17', today: today),
      isFalse,
      reason: 'the server compares proUntil >= today, so today still counts',
    );
  });

  test('the day after expiry is still covered, as grace', () {
    expect(
      showAdsFromCache(
          cachedShowAds: false, proUntil: '2026-08-16', today: today),
      isFalse,
      reason: 'renewal day pushes proUntil forward only once the app syncs; a '
          'one-day cushion keeps a renewing subscriber from seeing ads in the '
          'gap, and absorbs device/server timezone skew',
    );
  });

  test('an entitlement that lapsed for real → ads on', () {
    expect(
      showAdsFromCache(
          cachedShowAds: false, proUntil: '2026-08-15', today: today),
      isTrue,
      reason: 'the cache must expire on its own, or a lapsed subscription would '
          'stay ad-free forever offline',
    );
  });

  test('ad-free with no expiry date is an admin grant and is kept', () {
    expect(
      showAdsFromCache(cachedShowAds: false, proUntil: null, today: today),
      isFalse,
      reason: 'showAds can be set to 0 directly in the DB with no proUntil; '
          'that grant has no expiry to check',
    );
  });

  test('an unparseable date keeps the user ad-free', () {
    expect(
      showAdsFromCache(
          cachedShowAds: false, proUntil: 'not-a-date', today: today),
      isFalse,
      reason: 'never punish a payer for a malformed field; the next successful '
          'sync corrects it',
    );
  });

  test('an empty date string is treated as absent, not as expired', () {
    expect(
      showAdsFromCache(cachedShowAds: false, proUntil: '', today: today),
      isFalse,
    );
  });
}
