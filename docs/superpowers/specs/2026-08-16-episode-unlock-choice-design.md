# Episode unlock: choose rewarded ad or VIP

**Date:** 2026-08-16
**Status:** Approved, ready for implementation plan

## Goal

When a user taps a locked episode, offer an explicit choice: watch a rewarded
ad to unlock this one episode, or go VIP to unlock everything. Today the gate
offers only "watch a video / not now".

Also fix the defect that makes the VIP half of that choice meaningless: buying
VIP does not currently silence the ad gate.

## Current behaviour (verified 2026-08-16)

"Locked" is not a persisted field. An episode is unlocked iff it appears in the
per-anime watched list in GetStorage.

| Concern | Location |
|---|---|
| Gate decision (`!alreadyWatched`) | `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart:204-210` |
| Pro check | same file, `:212` — `if (_ads.adsEnabled)` |
| Opt-in prompt | same file, `:213-220` |
| Declined → notice, return | same file, `:221-228` |
| Loading dialog + rewarded ad | same file, `:238-271` |
| Unlock + persist | same file, `:303-306` |
| Already unlocked → interstitial | same file, `:307-310` |
| Ad service | `lib/app/controllers/ads_service.dart` |
| Opt-in dialog widget | `lib/app/views/views/rewarded_optin_dialog.dart` |
| Per-user pro flag | `lib/app/data/global_settings_provider.dart:37` (`globalShowAds`) |
| `showAds` parsed from `/user` | `lib/app/data/storage_service_provider.dart:137-154` |

### The defect

`ads_service.dart:14`:

```dart
bool get _showAds => _config?.showAds ?? true;
bool get adsEnabled => _showAds;                 // :18
```

`_config` is `ServerConfig`, read once in `onInit` from the GetStorage
`serverConfig` cache written from the Firestore `noonAnime/appConfig` doc. That
is a **global kill switch**, not the per-user pro flag.

The per-user flag is `GlobalSettingsProvider.globalShowAds`, set from the
backend `/user` response, which the server derives from `proUntil`. The gate
never reads it. Therefore a user with an active VIP subscription still sees
"Unlock this episode — watch a short video". The comment at
`billing_service.dart:31` claiming pro users already skip the gate is incorrect.

## Design

### 1. Three-way choice dialog

In `rewarded_optin_dialog.dart`:

```dart
enum UnlockChoice { watchAd, goVip, dismissed }
```

`RewardedOptInDialog` gains an optional `showVipOption` flag. When set, it
renders three actions and pops an `UnlockChoice`:

- **Watch ad** (primary) → `UnlockChoice.watchAd`
- **Go VIP** (accent) → `UnlockChoice.goVip`
- **Not now** (text) → `UnlockChoice.dismissed`

When unset the widget is unchanged: two buttons popping `bool`.

The dialog continues to use `Navigator.of(context).pop(...)`, never
`Get.back()` — see the doc comment at `rewarded_optin_dialog.dart:4-9`. With
`get 4.7.2`, `GetNavigation.back` closes an open snackbar and returns without
popping, which hangs the dialog future forever.

In `ads_service.dart`, a **new** method alongside the existing one:

```dart
Future<UnlockChoice> showUnlockChoice({
  String title, String message,
  String? posterUrl, String? animeTitle, String? episodeLabel,
});
```

It wraps `Get.dialog<UnlockChoice>(..., barrierDismissible: true)` and maps a
`null` result (barrier tap / back) to `UnlockChoice.dismissed`.

`showRewardedOptIn()` keeps its existing `Future<bool?>` signature. The three
other callers — wallpaper download and set-wallpaper
(`wallpaper_detail_controller.dart:91`, `:117`) and reward points
(`reward_page_controller.dart:92`) — are untouched, as are the four existing
tests.

### 2. Gate rewiring

In `watch_anime_controller.dart`, replace the `showRewardedOptIn` call at
`:213-220` with `showUnlockChoice`, and branch:

- `watchAd` — existing path unchanged: loading dialog (`:238-266`),
  `showRewardedAd(optIn: false)` (`:268-271`), unlock on reward (`:303-306`).
- `goVip` — set `loadingVideo = false`, `Get.toNamed(Routes.VIP_PAGE)`. The
  episode stays locked. No `AppNotice` — the user did not decline, they chose
  the other path. On return from `/vip`, re-check `_ads.adsEnabled`; if it is
  now false the purchase succeeded, so retry `getEpisodeInfo(episode: episode)`
  once so the episode plays instead of requiring another tap.
- `dismissed` — existing behaviour at `:221-228`: `AppNotice` "Episode locked",
  `loadingVideo = false`, return.

### 3. VIP silences the gate

In `ads_service.dart`, `_showAds` becomes the conjunction of the global kill
switch and the per-user pro flag:

```dart
bool get _showAds {
  if (_config?.showAds == false) return false;          // global kill switch
  if (Get.isRegistered<GlobalSettingsProvider>() &&
      Get.find<GlobalSettingsProvider>().globalShowAds.value == false) {
    return false;                                        // pro / VIP user
  }
  return true;
}
```

`globalShowAds` is an `RxBool` read at call time, so a verified purchase takes
effect immediately — `billing_service.dart:170` already re-pulls
`loadMyDataFromServer()` after verification.

Separately, `onInit:28` currently does `if (!_showAds) return;` before
constructing `AdmobAdsController`. With pro folded into `_showAds`, a user who
is VIP at launch would get a null `_admob` for the whole session, so ads would
never return if their subscription lapsed mid-session. Construction moves to
depend on the **global config only**; whether an ad is *shown* stays gated on
the combined `_showAds` (already checked at `:42` and `:67`).

This is what makes the cross-device story work without any per-episode
records: same Google account → Restore purchases → `/user` returns
`showAds=0` → `adsEnabled` false → the gate at `:212` is skipped entirely and
every episode plays.

### 4. Already-unlocked episodes

Unchanged. `watch_anime_controller.dart:307-310` already shows a non-blocking
interstitial for episodes that are already in the watched list, and
`showInterstitialAd` already no-ops for pro users (`ads_service.dart:42`).

### 5. Snackbar fix on the new critical path

`vip_page_controller.dart:22` uses `Get.snackbar`, which in this app always
throws `No Overlay widget found` and leaves `GetNavigation.back` returning
early without popping — breaking `Get.back()` for the rest of the session.
Since the unlock dialog now routes into `/vip`, this sits on the critical path.
Replace with `AppNotice.show()` (`lib/app/views/views/app_notice.dart:18`).

## Testing

Extend `test/rewarded_optin_dialog_test.dart`:

1. `showUnlockChoice` returns `UnlockChoice.watchAd` when "Watch ad" is tapped.
2. Returns `UnlockChoice.goVip` when "Go VIP" is tapped.
3. Returns `UnlockChoice.dismissed` when "Not now" is tapped.
4. Returns `UnlockChoice.dismissed` when the barrier is tapped.
5. Two-button mode still returns `bool?` — the four existing tests must pass
   unmodified.

New coverage for the gate fix:

6. `AdsService.adsEnabled` is false when `globalShowAds` is false, even with the
   global config allowing ads.
7. `adsEnabled` is false when the global kill switch is off, regardless of
   `globalShowAds`.

Verify with `flutter analyze` (baseline: 0 errors, 0 warnings, 126 info-level
lints) and `flutter test`.

## Out of scope

- Any backend change. Unlocks stay local to GetStorage, as today. VIP is the
  cross-device mechanism, not per-episode sync.
- The `POST /user/unlockEpisode` and `GET /user/unlockedEpisodes` endpoints that
  exist in `index.php:152-160` and the `unlockedEpisodes` table. They are
  coin-based and unused by the app; they stay unused.
- The unused coin economy in `reward_page_controller.dart:76-85`, `:142-147`.
- The lenient policy at `watch_anime_controller.dart:291-292` where a `null`
  result (no ad inventory) unlocks the episode for free. Left as-is.
- Settings discoverability. Settings has no bottom-nav item
  (`home_screen_view.dart:42`) and is reachable only via the gear in the My List
  app bar (`small_anime_list_grid_view.dart:363`). Noted, not addressed here.
