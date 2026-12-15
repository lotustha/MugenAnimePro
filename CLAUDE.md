# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Mugen Pro** (Play `com.mugenstream.pro`, listing title "Mugen Pro", Firebase project
`mugenanime-7482f`) was rebuilt on 2026-12-15 from the code of **Kiro**
(`D:/surajanime-next`, branch `feat/kiro-next` at af9dd9c), recoloured mint. The Dart package
is still called `suraj_anime`, on purpose: it keeps Kiro's ~1,300 imports byte-identical so
later Kiro changes port across with a plain diff. It is an identifier, never shown.

- **The name.** Everything a person reads says Mugen Pro, from `kAppName` in
  `lib/app/utils/app_identity.dart`. Kiro-named *identifiers* (`KiroTokens`, `KiroMark`,
  `kiro_*.png`, `ic_stat_kiro`, `kiro_accent`) are kept for the same porting reason.
- **What points at Mugen Pro, not Kiro:** applicationId/namespace, MainActivity's method
  channels (`com.mugenstream.pro/...`), `kPlayPackage`, `MugenApiService.appSlug`
  (`mugen-pro`, listed in mugenstream.fun `/api/apps`), the in-app FCM topic
  `inapp_com_mugenstream_pro`, VIP products `mugen_vip_1m|3m|12m`, the Firestore document
  `mugenPro/appConfig`, the settings links, the AdMob App ID (Google's TEST id until the
  owner creates a Mugen Pro AdMob app).
- **Config seed.** `mugenanime-7482f` had no Firestore database on 2026-12-15, so a first
  launch writes `kDefaultServerConfig` (`lib/app/utils/default_server_config.dart`) into the
  `serverConfig` cache; the Firestore document, once created, replaces it on the next read.
- **Signing.** Play's upload key for `com.mugenstream.pro` is **NooN's upload key**
  (`noonanime.jkd`, alias `noonanime`, SHA1 `5E:BC:19:...:B7:55`), proven by an upload on
  2026-12-15 (the debug key and Kiro's key were refused). Put a copy at
  `android/upload-keystore.jkd` with `android/key.properties` (`storeFile=../upload-keystore.jkd`);
  both are gitignored and never committed. Without them a release build is debug-signed,
  which Play refuses.

- Sub/Dub come from the anikoto provider of the Cooren/Mugen API
  (`https://api.mugenstream.fun/anime/anikoto`, `ServerConfig.anikotoApi`).
- Hindi comes from the hindianime API exactly as NooN uses it.
- Manga comes from Suraj's own `index.php` mangabats scraper (`/manga/*`, served
  through `serverConfig.hindiAnimeApi`). App code is in `lib/app/data/manga/` and
  the `manga_home`, `manga_detail`, `manga_reader`, `manga_history` and
  `manga_downloads` modules.
- `lib/app/data/sources/` holds the `CatalogueSource` interface, the two
  implementations and `Catalogue` (routing only: `sourceById`, `sourceFor`,
  `sourceForDetailUrl`; there is no global language mode). UI code asks
  `Catalogue` for a source; it never picks an API itself. Design: `docs/superpowers/specs/2026-09-08-suraj-anime-design.md`.
- News and Wallpapers come from MugenStream (`https://mugenstream.fun`) through
  `MugenContentApi` in `lib/app/data/content/`; the modules are `news` and
  `wallpapers`. A wallpaper tile is the small file its picture's host already
  publishes, picked by `wallpaperTileUrl` in `lib/app/data/content/wallpaper.dart`.
  The preview downloads the picture once into the originals cache, and Save, Set
  and Share reuse that file. Nothing calls `/_next/image`, and no server change
  was made for these tabs. Design: `docs/superpowers/specs/2026-12-03-news-wallpaper-tabs-design.md`.

Firebase project is **`mugenanime-7482f`** (Firestore `mugenPro/appConfig`, FCM,
Crashlytics, Auth). User data (favourites, history, comments, ratings, VIP,
watch party) is **shared with NooN's PHP backend** on the same VPS.

## Common Commands

```bash
# Run the app (debug)
flutter run

# Static analysis (run before every commit)
flutter analyze

# Install dependencies
flutter pub get

# Build release APK
flutter build apk --release

# Build release App Bundle (for Play Store)
flutter build appbundle --release

# Redraw the logo PNGs (launcher icon, splash images, status-bar icon) from the
# mark's geometry, then apply them
python -I tool/make_kiro_assets.py assets/logo
dart run flutter_launcher_icons          # config: flutter_launcher_icons.yaml
dart run flutter_native_splash:create    # config: pubspec.yaml
```

## Architecture

### State Management: GetX MVC

Every feature follows the GetX module pattern with three layers:
```
lib/app/modules/<FeatureName>/
  bindings/   # Dependency injection — registers controllers
  controllers/ # Business logic, extends GetxController or GetxService
  views/       # UI widgets, uses Get.find<Controller>() or extends GetView<T>
```

All bindings use `fenix: true` on controllers that can be navigated away from and back to, so the controller is automatically recreated when the route is pushed again.

### Startup Flow (`lib/main.dart`)

1. `ensureInitialized()` — awaits Firebase init, GetStorage init, then fetches `appConfig` from Firestore (`mugenPro/appConfig`) and caches it in GetStorage as `serverConfig`.
2. `GlobalSettingsProvider` and `NotificationService` are put into Get.
3. `LocalStorageService` is put into Get (loads user lists, watch history, syncs with backend).
4. Initial route is determined: `ONBOARDING → LOGIN → HOME_SCREEN` based on GetStorage flags.

### Key Services (`lib/app/data/` and `lib/app/controllers/`)

| Service | Purpose |
|---|---|
| `ApiServiceProvider` | All anime/manga API calls. Uses `dioExternalServer` (pointing to `serverConfig.hindiAnimeApi`). Also calls AniList GraphQL for schedule/metadata. |
| `GlobalSettingsProvider` | App-wide reactive state: current playing anime/episode, progress bar, app settings (`AppSettings`), ad visibility. |
| `LocalStorageService` | User's favorite anime list, watch history, watched episode tracking, notification subscriptions. Syncs to backend on every mutation via `/user` POST. |
| `UnityAdsController` | Unity Ads SDK (Android-only). Loaded at startup in `InitialBinding`. Provides interstitial and rewarded video ads. |
| `NotificationService` | Firebase Cloud Messaging. Subscribes/unsubscribes to FCM topics per anime title (`{sanitized_title}_hindi`). |

### Server Configuration

All backend URLs come from Firebase Firestore (`mugenPro/appConfig`), parsed into `ServerConfig` and stored in GetStorage. `ApiServiceProvider` reads this on `onInit()`. The most important field is `hindiAnimeApi` — the custom Hindi anime REST API base URL.

If `serverConfig` is not yet in GetStorage (first launch or cleared), `ApiServiceProvider.onInit()` returns early and API calls will fail silently. The app can still show the home screen with degraded functionality.

### Navigation Routes (`lib/app/routes/`)

Routes are declared as string constants in `app_routes.dart` and registered with GetPages in `app_pages.dart`. The initial route is `Routes.HOME_SCREEN` (`/home-screen`).

### Bottom Navigation (Home Screen)

`HomeScreenView` hosts up to five nav tabs (`HomeTab` in `home_screen/home_tabs.dart`) plus Settings:
- Home: `HiAnimeHomeView` — Anime browse/trending (see Home below)
- Manga: `MangaHomeView` (embedded) — Manga browse
- News: `NewsView` — MugenStream posts
- Wallpapers: `WallpapersView` — MugenStream wallpapers
- My List: `SmallAnimeListGridView` — User's saved anime list
- `SettingsView` — reached from inside other pages; no nav item

News and Wallpapers are switched by `newsEnabled` / `wallpapersEnabled` in `mugenPro/appConfig`. Both are on when the field is missing; `false` turns a tab off from the next launch. A tab's position is `HomeScreenController.indexOf(tab)` (or `show(tab)`), never a fixed number: with Wallpapers off, My List is the fourth item. Manga, News and Wallpapers are built the first time they are opened.

In-app message links (`mugenanime://news/<slug>`, `mugenanime://news`, `mugenanime://wallpapers`) open the article or the tab through `resolveMugenLink` in `lib/app/data/mugen_message_center.dart`; a link to a tab that is off opens the website instead.

### Home (`lib/app/modules/HiAnimeHome/`)

One mixed Sub/Dub + Hindi feed. `HomeFilter` (`lib/app/data/sources/home_filter.dart`, `LanguageFilter` all/subDub/hindi, persisted) drives the pills `All | Sub/Dub | Hindi`. Helpers that merge the two catalogues are in `lib/app/data/sources/mixed_feed.dart`. `HiAnimeHomeController` loads both catalogues in parallel and caches each in GetStorage (`homeFeed_anikoto`, `homeFeed_hindi`). `HiAnimeHomeView` is a sliver list: header + pills, billboard (`home_billboard.dart`), Continue watching row, Top 10, poster rows (`home_row.dart`); tapping a poster opens the preview sheet (`home_preview_sheet.dart`). View all (`ViewMoreArgs`) and search query both catalogues and filter with local chips. Manga never reads `HomeFilter`; the manga home caches under `manga_home_cache` in the `manga` box.

### Video Playback

Native by default: `video_player` (ExoPlayer) plays direct HLS. The web player (`flutter_inappwebview`, `WatchAnimeView`) is the Settings → Playback → Player option (`Native (recommended)` / `Web player`) and the automatic fallback: an 8 s first-frame watchdog (`kFirstFrameTimeout`) or an init error switches that server to web with a one-line notice. Code is in `lib/app/modules/watch-anime/playback/`:

- `resolvePlayback` (`playback_resolver.dart`) returns a `NativePlan` or `WebPlan`. Anikoto servers carry `sources`/`subtitles`/`headers` plus the episode intro/outro; Hindi fireplayer embeds resolve through `fetchVideo`; everything else goes to web.
- `PlaybackSurface` (`playback_surface.dart`) is what `WatchAnimeController` drives (play, pause, seek). The web player and the native one (`native_playback_controller.dart`, `native_player_view.dart`, `native_player_controls.dart`) both implement it, so watch-party follow works with either.
- Native overlay: `native_player_controls.dart` draws the top bar, centre transport, two-row bottom bar, lock, Skip pill and next-episode countdown; `native_player_scrubber.dart` adds intro/outro marks and a time bubble. `native_player_gestures.dart`: double-tap seek streaks, 2× hold, drag to seek, plus pinch zoom and brightness (left) / volume (right) swipes in fullscreen only; locked blocks every gesture. `device_levels.dart` (`screen_brightness` + `volume_controller`) restores brightness on leaving fullscreen, leaving the page or switching episode; volume is not restored. `native_player_sheet.dart` is one sheet for Quality, Subtitles (size, background), Speed and Server; choices persist via `NativePlayerPrefs`. `native_player_host_ui.dart` bridges the overlay to `watch_player.dart`. The web player and `PlayerChrome` are unchanged and web-only.
- Web player: the webview loads a player URL from the backend; JavaScript handlers bridge `onProgressUpdate` and `onVideoEnded` back to `WatchAnimeController`.

### Ads

- **Unity Ads** (`UnityAdsController`): rewarded + interstitial video, Android-only. Game ID `5922977`.
- The `globalShowAds` flag in `GlobalSettingsProvider` controls whether ads show; it's controlled server-side per user (`showAds` field from backend `/user` response).

## Important Directories

- `lib/` — Active app source code.
- `lib_refrence/` — **Reference/backup code only. Not compiled.** Contains older implementations used as copy-paste reference. Do not import from here.
- `assets/` — Fonts (Mulish, Poppins) and `assets/logo/` (the generated `kiro_*.png` and `google.png`).
- `android/app/` — Android-specific: `build.gradle`, `google-services.json`, ProGuard rules. Release signing: see "Signing" above.
- Set as wallpaper uses the `SET_WALLPAPER` permission and the `com.surajanime.watch/wallpaper` method channel in `MainActivity` (Dart side: `lib/app/utils/wallpaper_setter.dart`).

## Mint theme (Mugen Pro)

Kiro's navy surfaces are unchanged; the blue accent family in `KiroTokens` and `AppColors`
is mint. Contrast (WCAG 2.x):

| Token | Value | On | Ratio |
|---|---|---|---|
| `primaryContainer` / `AppColors.brand` (fills, the logo sun) | `#3EB489` | text `onPrimaryContainer` `#00281A` | 6.1:1 |
| `primary` / `secondary` (accent text, icons, progress) | `#6FDDB0` | `background` `#10141A` | 11.1:1 |
| `onPrimary` | `#003826` | `primary` | 7.9:1 |
| `tertiary` (stars, focus, cursor) | `#8BE3C0` | `background` | 12.2:1 |
| `onSecondaryContainer` | `#A6E3C8` | `secondaryContainer` `#1E4D3B` | 6.6:1 |
| `AppColors.brand` as a line/indicator | `#3EB489` | `#10141A` / `#1D1D1F` | 7.1 / 6.5:1 |

White on `#3EB489` is only 2.6:1: text on a mint fill is always dark. The Sub/Dub tag keeps
Kiro's sky blue (`CatalogueTagColors.subDub`), Hindi keeps saffron.

## Design System (Kiro)

Design source: `docs/design/kiro-stitch/` (one `code.html` per screen and
`kiro_design_system.md`); spec `docs/superpowers/specs/2026-12-06-kiro-design.md`.

- **Colours** come from `AppColors` (`lib/theme/app_color.dart`), never a literal:
  `background` `#1D1D1F`, `surface` `#262629`, `surfaceElevated` `#303034`, `border`
  `#3A3A3E`, `text` `#F5F5F7`, `textMuted`, `textFaint`. A literal colour is only for
  content (a scrim over art or video, another company's logo) and says why.
- **Actions** are off-white pills: `PrimaryButton` (`AppColors.action` with `onAction`
  text) and `SecondaryButton` (`actionSoft`), in `lib/widget/ui/app_buttons.dart`. The
  theme's `colorScheme.primary` is that off-white, so text on it must be dark.
- **The accent** `AppColors.brand` (`#007AFF`) is only for the logo, progress bars and
  scrubbers, the selected navigation marker, unread dots, links in running text, and
  focus. Never a button, chip or badge fill.
- **Type** comes from `lib/widget/ui/ui_tokens.dart` (`kDisplayStyle`, `kPageTitleStyle`,
  `kHeadlineStyle`, `kSectionTitleStyle` in Poppins 600; `kBody*`, `kCaption`, `kLabel*`
  in Mulish). Radii: `kPosterRadius` 6, `kCardRadius` 12, `kSheetRadius` 16.
- No gradient text, glow, blur or drop shadow; depth is a tonal step and a hairline.
  Copy is sentence case.
- **The logo** is `KiroMark` / `KiroWordmark` (`lib/widget/ui/kiro_mark.dart`), painted
  from the design's SVG. Notifications use the flat `@drawable/ic_stat_kiro`, not the
  adaptive launcher icon.
- Form fields are `AppTextField`; sheets are `AppSheet.show` (it draws its own handle).

### Tablet layouts

Spec `docs/superpowers/specs/2026-12-06-kiro-tablet-layout.md`. Phones never change:
a tablet branch is gated on `context.isTabletUi` / `context.layoutSize`
(`lib/app/utils/responsive.dart`), which is the window size class on a tablet (shortest
side ≥ 600 dp) and `compact` on a phone however it is held. `isTabletLayout` and raw
widths are also true for a phone turned sideways (the watch page rotates), so they are
not a gate for new tablet layouts.

- Pieces are in `lib/widget/ui/adaptive.dart`: `CenteredColumn` (inside a scroll view,
  never around one, or the margins stop scrolling), `columnInset` (side padding for a
  lazy list), `TwoPane`, `columnsForWidth`, and `tabletSurfaces` (wired once in
  `main.dart`: sheets at most 560, dialogs 480).
- Gutter is `pageGutter(context)`: 16 phone, 24 tablet. Columns: 640 (`kColumnMaxWidth`),
  720 for rows with thumbnails.
- A grid counts columns from the width it is given (`LayoutBuilder` +
  `columnsForWidth`), not from the window: inside the shell the pane is narrower.
- A layout switch (rotation, split screen) rebuilds around the same controllers; a
  subtree that moves between parents needs a `GlobalKey` or it loses its state.
- Flutter's default 800 × 600 test window is a tablet by this rule. A test of a phone
  layout sets its size (390 × 844); tablet tests use 776 × 1242 and 1164 × 776.

## Release Build Notes

- A release build must run its own pub step: `flutter build apk --release` **without**
  `--no-pub` (a stale plugin registrant otherwise fails the build). Afterwards
  `git checkout -- linux macos windows`.

- Signing: `android/key.properties` + its keystore when present (gitignored), else the debug keystore. Never commit either.
- ProGuard is enabled; rules are in `android/app/proguard-rules.pro`.
- Startup is cache-first for `serverConfig`: with a cached config the Firestore read is not awaited (refreshed in the background); only a first launch waits, bounded by `kServerConfigAttemptTimeout` per attempt, and the splash opens degraded after 6s regardless. The decision and retry loop are in `lib/app/utils/startup_config.dart` (tested in `test/startup_config_test.dart`); `main.dart` only wires Firestore and GetStorage in.

## Localization

`lib/generated/locales.g.dart` is auto-generated. The app defaults to `'en'` locale with fallback. Do not hand-edit `locales.g.dart`.
