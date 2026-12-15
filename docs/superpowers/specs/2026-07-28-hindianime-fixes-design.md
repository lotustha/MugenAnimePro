# NooN Hindi Anime — AdMob, Notifications, Database & Pro Settings

**Date:** 2026-07-28
**Scope:** One Flutter app (`suge_anime`, pkg `com.noonanime.watchhindi`) + one PHP backend
(`/www/wwwroot/hindianime.mugenstream.fun` on `185.194.218.69`, aaPanel/nginx/MySQL).

---

## Background / evidence (all verified against the live system)

- **SSH host is `185.194.218.69`** (the `.68` given was a typo; nothing answers on `.68`).
- **DB connects fine.** `configuration.php` → `sql_anime_mugenstream_fun`. Hindi app uses tables
  `userTableHindi` + `unlockedEpisodes`.
- **`userTableHindi` has 0 rows.** A live `POST /user` returns a PHP fatal:
  `Field 'favoriteMangaList' doesn't have a default value` — MySQL strict mode rejects
  `upsertUser()`'s INSERT because several NOT-NULL columns have no default and aren't supplied.
  **Every save has always 500'd → no user data, no `showAds`, no favorites.** Root cause of #1,
  and a cascade cause of the favorite-notification failure.
- **FCM pipeline works.** Validate-only send → HTTP 200. `corn.php` scrapes 22 items with correct
  season/episode parsing; cron runs every 10 min. It reports "no new episodes" only because its
  cache already holds current keys; it will fire on the next genuinely-new drop.
- **App unsubscribes new-episode alerts by default.** `newEpisodeAlerts` defaults to `false`
  (`global_settings_provider.dart:29`) → startup calls `unsubscribeFromTopic("all_hindi")`.
- **Rewarded ads auto-play** with no opt-in (episode tap, wallpaper download/set).

---

## Item 1 — Database write path (backend, highest priority; unblocks the rest)

**Fix (server, `index.php` + one-time SQL):**
1. `ALTER TABLE userTableHindi` — give the NOT-NULL/no-default columns a default so partial inserts
   succeed: `favoriteMangaList`, `favoriteHindiAnimeList`, `watchMangaHistory`,
   `watchHindiAnimeHistory`, `notificationSubscriptionList`, `notificationHindiSubscriptionList`
   → `DEFAULT NULL` (nullable). Idempotent; run once.
2. Add `proUntil DATE NULL` column (used by Item 4).
3. Rewrite `upsertUser()` to also persist `notificationSubscriptionList` (the app sends it and reads
   it back) and to be defensive.
4. Rewrite `getUserDetails()` to return an **explicitly-typed** payload:
   - `showAds` as an **int** derived from `proUntil`: `showAds = (proUntil != null && proUntil >= today) ? 0 : 1`.
     (So ads auto-resume after the date with no cron.)
   - list columns (`favoriteAnimeList`, `watchAnimeHistory`, `notificationSubscriptionList`) return
     `"[]"` instead of SQL `NULL`, so the app never `jsonDecode(null)`.
5. Convert the uncaught `mysqli_sql_exception` into a JSON error response (no HTML 500).

**Fix (app, `storage_service_provider.dart`):**
- Null-safe `loadMyDataFromServer()`: guard every `jsonDecode(...)` (`?? '[]'`), so a missing field
  never aborts loading.

## Item 2 — Notifications (app)

1. `global_settings_provider.dart` — default `newEpisodeAlerts: true`.
2. One-time migration in `NotificationService`: if `ne_alerts_migrated_v2` unset, set the stored
   toggle ON once and `subscribeToTopic("all_hindi")`, so existing users (who saved `false`) also
   start receiving alerts. Users can still opt out.
3. Favorite topics: once #1 (DB) is fixed, `POST /user` succeeds and
   `setFirstTimeFavoriteNotification()` runs. Also make favorite `<title>_hindi` subscription
   independent of the server POST (subscribe client-side when a favorite is added / on load),
   so a server hiccup can't block it.
4. **Known residual risk (noted, not silently ignored):** favorite topics only match when the app's
   catalog title equals watchanimeworld.top's title after sanitize. If titles diverge for some shows,
   those favorites won't alert. Out of scope for this pass; flagged for follow-up.
5. `corn.php`: no functional change required. Optional cosmetic: set `BASE_URL` to the real
   `watchanimeworld.top`. Leave cache/seed behavior as-is.

## Item 3 — AdMob "Rewards – User Choice Policy" (app)

Add a **centralized opt-in prompt** before any rewarded ad, so the user explicitly chooses.

- `AdsService.showRewardedAd({bool optIn = true, String rewardTitle, String rewardMessage})`:
  when `optIn` and ads are enabled, first show a dialog describing the reward with **Watch / Cancel**.
  Cancel → return `false` (caller keeps content gated) without ever loading an ad.
- **Episode unlock** (`watch_anime_controller.dart`): replace the immediate "Loading ad to unlock…"
  auto-play with the opt-in dialog ("Watch a short video to unlock this episode?" → Watch/Cancel);
  only after Watch show the loading spinner + ad.
- **Wallpaper download / set** (`wallpaper_detail_controller.dart`): opt-in before the ad.
- **Reward page** `watchAd()`: add the same reward-preview prompt for consistency.

## Item 4 — `settings.php` admin page (new backend file)

Password-gated admin tool to grant ad-free/pro status per account.

- **Auth:** login form; admin password stored in a server-side config value **not** committed to the
  app repo (e.g. a `define('ADMIN_PANEL_PASSWORD', …)` in a new `admin_config.php`, chmod-protected).
  PHP session after login. No public access.
- **Lookup by email:** enter an email → resolve to the `userTableHindi` row (uid).
- **Actions per user:** show email / uid / coins / current `proUntil` / effective `showAds`; set
  "Ad-free until" date (writes `proUntil`); "Remove pro" (clears `proUntil`). Optional recent-users list.
- **Effect:** `getUserDetails()` derives `showAds` from `proUntil` (Item 1.4). The app already reads
  `showAds` → `globalShowAds`, and `RewardPageController.isPremiumActive` already treats
  `globalShowAds == false` as premium. No further app change needed for pro to take effect.

---

## Order of work (dependency-first)
1. **Backend DB fix** (Item 1) — unblocks saves, `showAds`, and the favorite cascade. Verify with a
   real `POST /user` → row created → `GET /user` returns typed payload.
2. **`settings.php` + `proUntil`** (Item 4) — reuses Item 1's schema/response.
3. **App notifications** (Item 2) — default ON + migration + null-safety.
4. **App AdMob opt-in** (Item 3) — independent; can land anytime.

## Deployment / verification
- Backend changes are **live immediately**; back up `index.php` before editing (aaPanel already keeps
  `.bak-*`). Verify each with curl.
- App changes require a **rebuild** (`flutter analyze` + release build) by the user; not auto-deployed.
- No secrets (admin password, DB creds, service-account) are committed to the app repo.

## Out of scope
- Cross-source title normalization for favorite topics (flagged in Item 2.4).
- Migrating the Hindi app onto its own dedicated `sql_hindianime_*` DB (current shared DB works).
