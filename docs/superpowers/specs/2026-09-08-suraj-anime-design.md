# Suraj Anime — design

Date: 2026-09-08. Status: approved in conversation (approach A), building.

## What it is

Suraj Anime (`com.surajanime.watch`) is a new Play Store app built from the
NooN Anime (Hindi) codebase, serving **Sub, Dub and Hindi** anime in one
app. Sub and Dub come from the anikoto provider of the Cooren/Mugen API
(`https://api.mugenstream.fun/anime/anikoto`); Hindi comes from the existing
hindianime API (`https://hindianime.mugenstream.fun`). Everything NooN has
today ships with it: downloads, watch party, comments, ratings, VIP, trending
shelves, auto-skip, crash reporting, and the test suite.

Decisions taken with the owner:

| Question | Decision |
|---|---|
| Base code | Fork `noon-anime-hindi` (this repo's `master` = NooN 14.10.07). Old Suraj code kept as `legacy/v4`. |
| Identity | `com.surajanime.watch`; **new Firebase project `suraj-anime-watch`** (own Firestore `surajAnime/appConfig`, FCM, Crashlytics, Auth). |
| Catalogue | One catalogue with a persisted **language mode** Sub / Dub / Hindi. No cross-source title matching (phase 2 at most). |
| User data | **Shares NooN's backend and database** (`/user`, comments, ratings, party, trending). Sub/Dub favourites are invisible in NooN (different ids); Hindi ones are shared. |
| Monetisation | AdMob + VIP, NooN's model. Test ad ids until the owner's AdMob app exists; Play subscriptions `suraj_vip_1m/3m/12m` to be created by the owner. |
| Repo | `lotustha/surajanime`: this becomes `master`; old code on `legacy/v4`; `feat/gamification` untouched. |
| Branding | Logo/icon/splash art from `legacy/v4` `assets/logo/`. |
| Signing | The upload keystore already in git (`android/app/noonanime.jkd`); Play issues Suraj its own app-signing key. |

## Architecture

```
UI (unchanged NooN modules)
   │  asks for "the catalogue"
   ▼
Catalogue (GetxService)            LanguageMode {sub, dub, hindi}  ← persisted
   │  source = mode.isHindi ? hindi : anikoto
   ├── HindiAnimeSource   → ApiServiceProvider (today's hindianime calls)
   └── AnikotoSource      → Cooren API, mapping ported from legacy/v4
```

`CatalogueSource` is one interface:

```dart
abstract class CatalogueSource {
  CatalogueId get id;                                   // hindi | anikoto
  Future<HomeFeed> home();                              // rows for the home page
  Future<List<SmallAnimeDetail>> browse(String api, int page);
  Future<List<SmallAnimeDetail>> search(String keyword, {String? genre, int page});
  Future<AnimeDetailBundle> details(String id);         // Anime + seasons + recommended
  Future<List<Episode>> episodes(String id, {Season? season});
  Future<EpisodeInfo> servers(Episode episode);         // sub/dub/raw groups
  Future<VideoSource?> source(Server server);
}
```

Every `SmallAnimeDetail` and `Episode` carries `source: CatalogueId`
(serialised; absent ⇒ `hindi`, so NooN-era favourites and history still
open). `Catalogue.sourceFor(item)` resolves the right implementation for
anything that outlives the current mode: My List, history, downloads, party
rooms, notification deep links.

### Language mode

- `LanguageMode` is a `GetxService` with `Rx<LanguageMode> mode`, stored in
  GetStorage (`catalogueLanguageMode`), default **Sub** on a fresh install.
- Home shows a three-chip selector above the hero row; changing it reloads
  the home controller's rows from the selected source. Search and browse use
  the current source. The detail and watch pages use the item's own source.
- Sub vs Dub on anikoto: same catalogue, different server group. In Dub mode
  the watch page pre-selects the dub group and lists show only titles with
  `dub > 0`; in Sub mode the sub group. Hindi mode is NooN unchanged.

### Anikoto specifics

- Details carry the full episode list (`/info`), no seasons. `WatchAnimeController._initSeasons` falls through to `catalogue.episodes(anime)` when the season list is empty instead of stopping with an empty page.
- Servers: `/watch/{episodeId}?type=softsub|dub`. Iframe servers (megaplay and friends) play through the existing wrapped-iframe path (`needsIframeWrapper` learns the new hosts); HLS-only servers are shown last and play through the same webview (`hls` type) — native HLS playback is phase 2.
- Downloads: hidden for anikoto items at launch (the downloader is built around fireplayer's `do=getVideo` flow). Phase 2.
- "Best this week/month" shelves and the community comments shelf: shown in Hindi mode only (they are hindianime-keyed on the shared backend).
- AniList next-episode countdown and the schedule page: source-agnostic, unchanged.

## Backend touch-points (shared VPS backend)

- `verifyVipPurchase` (index.php) must verify against the **caller's package**: accept `package` in the request, whitelist `com.noonanime.watchhindi` and `com.surajanime.watch`; the Play service account needs the Suraj app granted in Play Console (owner).
- Episode alerts (`corn.php` → `fcm.php`) send through NooN's Firebase project; Suraj's project needs its own service account added to `fcm.php` so both projects receive `all_hindi` / `<title>_hindi`. Phase 2 unless time allows; Suraj still receives its own Firebase notifications otherwise.

## Config (`surajAnime/appConfig` in the new project)

Same schema as NooN's `ServerConfig` plus `anikotoApi`. Seeded with NooN's
values for the shared backend, `anikotoApi`, `secureScreen: false`,
`watchPartyEnabled: true`, and Google's **test** AdMob ids until the owner
supplies real ones. Read cache-first exactly as NooN does.

## Testing

Unit tests per source mapping (anikoto JSON fixtures → models), for
`LanguageMode` persistence and source routing, for the `source` tag
round-trip on `SmallAnimeDetail`/`Episode`, and for `needsIframeWrapper`
with the anikoto hosts. The existing 468 NooN tests keep passing.

## Release checklist (owner)

1. AdMob: create the app + interstitial + rewarded units → paste into `surajAnime/appConfig`.
2. Play Console: create the app, upload the first AAB, add the Play App Signing SHA-1 to Firebase (Google sign-in), grant `play-billing-verifier@noon-anime.iam.gserviceaccount.com` access, create `suraj_vip_1m/3m/12m`.
3. Firebase console: enable Google sign-in provider (support email) — one click.
4. Listing: screenshots, privacy policy URL.
