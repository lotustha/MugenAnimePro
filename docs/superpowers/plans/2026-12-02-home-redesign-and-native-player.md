# Home redesign + one Sub/Dub/Hindi feed + native player — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Home becomes a streaming-style page (billboard, dense poster rows, Top 10, preview sheet) showing Sub/Dub and Hindi together behind `All | Sub/Dub | Hindi` pills; episodes play in a native HLS player by default with the web player as a setting and automatic fallback; the Manga home is cached on the phone.

**Architecture:** Data first (HomeFilter, mixed-feed helpers, two-catalogue home controller — from the unified-home plan), then the new Home UI built from new Home-only widgets (`HomeBillboard`, `HomeRow`, `HomeTop10Row`, `HomePreviewSheet`), then the player: richer `Server` model, a pure `PlaybackResolver`, a `PlaybackSurface` abstraction behind `WatchAnimeController`, and a `video_player`-based native view.

**Tech Stack:** Flutter, GetX, GetStorage, Dio, `video_player` (already a dependency), `cached_network_image`. No new packages.

**Specs (binding):**
- `docs/superpowers/specs/2026-12-02-unified-home-design.md` — what data Home shows, filters, badges, dual cards, mixed View all, mixed search.
- `docs/superpowers/specs/2026-12-02-home-redesign-design.md` — how Home looks (replaces the unified-home spec's "no restyle" non-goal).
- `docs/superpowers/specs/2026-12-02-native-player-design.md` — native player, preference, fallback.
- `docs/superpowers/plans/2026-12-02-unified-home.md` — Tasks 1, 2, 3, 5, 6 are executed **as written there** (its Task 4 is replaced by Tasks 4–7 below).

## Global Constraints

- Worktree `D:\surajanime-home`, branch `feat/unified-home`. Before Task 1: `git merge master` (fast-forward plus master's manga reader fix; the uncommitted Task 1 work in progress does not overlap). Never touch `D:\surajanime` or `D:\surajanime-manga`. Delete the throwaway worktree `D:\surajanime-redesign` (branch `feat/home-redesign`) after copying `lib/app/modules/HiAnimeHome/views/home_spotlight.dart` to the scratchpad as reference for Task 4.
- Task 1 is half done and uncommitted in the worktree (`home_filter.dart`, `home_filter_test.dart`, `catalogue.dart` and callers edited, `language_mode_bar.dart` deleted). Resume it; don't restart it.
- GetX MVC; `fenix: true` on controllers; never edit `lib/generated/locales.g.dart`; never import from `lib_refrence/`.
- `flutter analyze` ≤ the branch baseline (124 at plan time; re-measure at Task 1 Step 1). Full `flutter test` green before every commit. Never run two Flutter/Gradle commands at once.
- Revert pub-get churn in `linux/ macos/ windows/` generated plugin files; never commit it.
- Copy exactly as in the specs (pills `All`, `Sub/Dub`, `Hindi`; badges `Sub/Dub`, `Hindi`; `Watch in`; player options `Native (recommended)` / `Web player`; fallback notice `Playing in the web player — this server's stream didn't load`).
- No Netflix name, logo, "N" mark, fonts or wording anywhere (home-redesign spec, Anti-goals). Brand colour unchanged unless the user decides otherwise.
- Manga tab never reads `HomeFilter`.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Verify on the user's phone (adb device `RZCY308GP1A`, adb at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`) at the end of Tasks 7 and 12: `flutter build apk --release`, `adb install -r`, launch, screenshot to the scratchpad, read it.

## Review Focus

1. Unified-home Review Focus 1–5 still apply (catalogue down, late catalogue, untagged items, mixed View all paging, search filter mapping).
2. Billboard keeps the slide the viewer is on when the second catalogue arrives late. Test in Task 4.
3. Native stream requests carry the server's `Referer` on the master **and** segment requests; nothing else gets it. Test in Task 9 (resolver output) and verified on device in Task 12.
4. Native init error / no first frame in 8 s → web player for that episode with the notice, preference unchanged. Test in Task 11.
5. Watch party follow (play/pause/seek/playhead) works on the native surface exactly as on the web surface. Test in Task 10.
6. A stored `Server` JSON from before this change (no `sources`/`headers`) still parses and plays on the web player. Test in Task 8.

---

### Tasks 1–3: data layer (from the unified-home plan)

Execute `docs/superpowers/plans/2026-12-02-unified-home.md` **Task 1** (resume), **Task 2**, **Task 3** exactly as written, including their tests and commits. Their outputs this plan consumes: `LanguageFilter`, `HomeFilter`, `alternate`, `normaliseTitle`, `MixedCard`, `dedupeDual`, `catalogueOfItem`, `filterItems`, and the controller getters `heroItems`, `recentlyUpdated`, `recentlyAdded`, `cartoon`, `movies`, `showHindiShelves`, `bestWeek`, `bestMonth`.

### Task 4: Billboard + header + pills

**Files:**
- Create: `lib/app/modules/HiAnimeHome/views/home_billboard.dart` (`HomeBillboard(items)`, `spotlightMeta(SmallAnimeDetail)`; start from the reference `home_spotlight.dart` but as an **inset card** per the spec), `lib/app/modules/HiAnimeHome/views/home_header.dart` (`HomeHeaderBar` — transparent→solid app bar driven by the home `ScrollController`; `HomeFilterPills` — `All / Sub/Dub / Hindi` + `Categories ▾` when `showHindiShelves`), `lib/widget/language_badge.dart` (`LanguageBadge(CatalogueId)` per unified-home spec).
- Test: `test/home_billboard_test.dart`

**Interfaces — Produces:** `HomeBillboard({required List<SmallAnimeDetail> items, required bool showBadges})`; `String spotlightMeta(SmallAnimeDetail)`; `HomeFilterPills()` (reads/writes `HomeFilter`); `HomeHeaderBar({required ScrollController scroll}) implements PreferredSizeWidget`.

- [ ] **Step 1: Failing tests:** `spotlightMeta` → `'TV  ·  12 eps  ·  13+'` for type TV, episodeCount 12, ageRating 13+; omits missing parts; movie adds duration. Widget: billboard with 3 items shows the first title, `Play` and `My List`; tapping My List calls `toggleFavorite` (fake `LocalStorageService`) and the label becomes `In My List`; with `showBadges` the `Hindi` badge shows for a hindi item; items list grows by appending (late catalogue) → the visible title is unchanged (Review Focus 2); empty list → placeholder of the same height, no exception. Pills: tapping `Hindi` sets `HomeFilter` to hindi; `Categories ▾` absent under `Sub/Dub`.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement (auto-advance 7 s, pauses while a pointer is down; dots; 0×0-window guard via `canLayoutCarousel`). **Step 4:** PASS + full test + analyze.
- [ ] **Step 5:** Commit `feat(home): billboard, header and language pills`.

### Task 5: HomeRow, Top 10 row, preview sheet

**Files:**
- Create: `lib/app/modules/HiAnimeHome/views/home_row.dart` (`HomeRow`, `HomePosterCard`, header with optional `See all`), `home_top10_row.dart` (`HomeTop10Row`), `home_preview_sheet.dart` (`showHomePreview(MixedCard card)`).
- Test: `test/home_rows_test.dart`

**Interfaces — Produces:**
- `HomeRow({required String title, required List<MixedCard> cards, required bool showBadges, VoidCallback? onSeeAll})` — renders nothing when `cards` is empty; poster sizes per spec by `context.windowSize`; decode caps scaled like `LatestEpisodeContainer`.
- `HomeTop10Row({required List<SmallAnimeDetail> items, required bool showBadges})` — first 10, outlined numerals.
- `Future<void> showHomePreview(MixedCard card)` — single: `Play`, `My List`, `More info`; dual: `Play in Sub/Dub`, `Play in Hindi` with subtitle `Watch in`; each opens that item's detail page (`AnimeDetailView` + `AnimeDetailBinding`, `arguments: item`).

- [ ] **Step 1: Failing tests:** HomeRow with 0 cards → `SizedBox.shrink`; with cards shows titles and `See all` only when `onSeeAll` given; badge visible only when `showBadges`; tap a single card → preview sheet with `Play`; dual card → sheet with `Watch in`, `Play in Sub/Dub`, `Play in Hindi`, tapping `Play in Hindi` navigates with the hindi item as argument; Top 10 shows numerals `1`…`10` for 12 items and nothing for 0.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze.
- [ ] **Step 5:** Commit `feat(home): poster rows, Top 10 and preview sheet`.

### Task 6: Continue watching row

**Files:** Create `lib/app/modules/HiAnimeHome/views/home_continue_row.dart`; Test `test/home_continue_row_test.dart`.

**Interfaces — Produces:** `HomeContinueRow()` — reads `GlobalSettingsProvider` (`globalMainAnime`, `globalShortAnimeDetail`, `globalAnimeEpisode`, `globalProgressBar`, `clearContinueWatching`) and `LocalStorageService.myWatchedHistoryList`; first card = in-progress (progress bar, `E<n>`, ×), then history deduped by title (max 15); in-progress tap → `Get.toNamed('/watch-anime', arguments: [short, main])` (today's resume), history tap → `showHomePreview`; `See all` → Watch history (`WatchAnimeHistoryView` + binding).

- [ ] **Step 1: Failing tests:** nothing in progress + empty history → renders nothing; in-progress + 2 history (one same title) → 2 cards, the first with a progress bar; × calls `clearContinueWatching`.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze.
- [ ] **Step 5:** Commit `feat(home): continue watching as a row`.

### Task 7: Assemble the new Home, retire the old pieces

**Files:**
- Modify: `lib/app/modules/HiAnimeHome/views/hi_anime_home_view.dart` — `HomeHeaderBar`, `CustomScrollView` slivers in the spec's **Order**: pills, billboard, continue, Top 10 (`bestWeek`, only when `showHindiShelves`), Recently Updated (`recentlyUpdated`, See all → unified-home Task 5 mixed listing once it exists, else today's listing), `HomePartyShelf`, `CommunityCommentsShelf` (when `showHindiShelves`), `DownloadsHomeSection`, Best this month (`HomeRow`, when `showHindiShelves`), Recently Added, Cartoon on Suraj, Latest Anime Movies, Recommended for you (`HomeRow` over `RecommendationService`); remove the floating `ContinueWatching` overlay; bottom spacer = nav bar + inset + 16.
- Modify: `home_party_shelf.dart` — no shimmer: render nothing while loading with no parties; render nothing when zero live parties (Join/View all remain reachable from the watch page and Settings — verify; if Settings has no entry, keep the two circles when empty).
- Restyle headers only (Poppins 17/700 white): `community_comments_shelf.dart`, `home_downloads_card.dart`.
- Delete: `customSlider.dart` (and `CustomSliderController` + binding registration if nothing else uses them), `continue_watching.dart`, `home_best_shelf.dart` (if unused after this). Keep `canLayoutCarousel` (used by the billboard) and its test.
- Test: `test/home_unified_view_test.dart` — the unified-home Task 4 widget assertions, ported to the new widgets (pill switching hides/shows the right rows per the Shelves table; badges only under All; dual card → `Watch in`).

- [ ] **Step 1:** Write the failing view test. **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** full test + analyze.
- [ ] **Step 5: On device:** release build, install, screenshot Home under All, Sub/Dub, Hindi; scroll to the bottom; check nothing hides under the nav bar and no grey placeholder circles. Fix what the screenshots show.
- [ ] **Step 6:** Commit `feat(home): streaming-style Home over one Sub/Dub + Hindi feed`.

### Tasks 7a–7b: View all + search (from the unified-home plan)

Execute unified-home **Task 5** and **Task 6** as written. In Task 5, `See all` callers are the new `HomeRow.onSeeAll` callbacks instead of `customSlider.dart`.

### Task 8: Server model carries streams, subtitles, headers, skip ranges

**Files:** Modify `lib/app/model/episode_info.dart` (`StreamSource`, `SubtitleTrack`, `SkipRange`; `Server.sources/subtitles/headers`; `EpisodeInfo.intro/outro`), `lib/app/data/sources/anikoto_source.dart` (`anikotoServers` + `servers()` pass-through). Fixture: save the live response to `test/fixtures/anikoto_watch_softsub.json` (fetch one with `curl` as in the spec; strip nothing). Test: extend `test/anikoto_source_test.dart`; new `test/server_model_test.dart`.

- [ ] **Step 1: Failing tests:** fixture → 4 servers, server 0 `sources[0].file` ends `master.m3u8`, `headers['Referer'] == 'https://megaplay.buzz/'`, 3 subtitles with `lang` English first; `EpisodeInfo.intro == SkipRange(89, 176)`, `outro == SkipRange(1324, 1413)`; a pre-change `Server` JSON (only id/serverId/label/type) parses with empty `sources`/`subtitles`/`headers` (Review Focus 6); `toJson`→`fromJson` round-trips the new fields.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze.
- [ ] **Step 5:** Commit `feat(player): servers carry their direct streams, subtitles and skip times`.

### Task 9: Player preference + PlaybackResolver

**Files:** Modify `lib/app/model/app_settings.dart` (`GeneralSettings.playerMode`, default `native`); create `lib/app/modules/watch-anime/playback/playback_resolver.dart`; modify `lib/app/modules/settings/views/settings_view.dart` (Playback → Player selector with the spec's copy). Test `test/playback_resolver_test.dart`, extend the settings model test if one exists (else add `test/app_settings_test.dart`).

**Interfaces — Produces:** `enum PlayerPreference { native, web }`; `sealed class PlaybackPlan` with `NativePlan(String url, Map<String,String> headers, List<SubtitleTrack> subtitles)` and `WebPlan(String embedUrl)`; `Future<PlaybackPlan> resolvePlayback(Server s, PlayerPreference p, {required Future<String?> Function(String embedUrl) fireplayerLink})` implementing the spec's 4 rules.

- [ ] **Step 1: Failing tests:** web pref → `WebPlan` even with sources; anikoto server with hls source → `NativePlan` whose headers equal exactly the server's headers (Review Focus 3); fireplayer embed with link → `NativePlan` with `fireplayerHeaders`; fireplayer throwing → `WebPlan`; plain embed → `WebPlan`; `GeneralSettings.fromJson` without `playerMode` → native.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze.
- [ ] **Step 5:** Commit `feat(player): choose native or web player per server`.

### Task 10: PlaybackSurface behind WatchAnimeController

**Files:** Create `lib/app/modules/watch-anime/playback/playback_surface.dart` (`abstract class PlaybackSurface { Future<void> play(); Future<void> pause(); Future<void> seekTo(int s); int? get playheadSeconds; bool get paused; bool get canSeek; }`, `WebPlaybackSurface` = today's JS calls moved verbatim); modify `watch_anime_controller.dart` (`PartyFollowTarget` members delegate to `activeSurface`; web stays default so behaviour is identical). Test `test/playback_surface_test.dart`.

- [ ] **Step 1: Failing tests:** with a fake surface set as active, `controller.pause()/play()/seekTo(42)` reach it and `canSeek/paused/playheadSeconds` read from it (Review Focus 5); with no surface, calls are no-ops.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze (existing watch-party tests must pass unchanged).
- [ ] **Step 5:** Commit `refactor(player): the watch controller drives a playback surface`.

### Task 11: Native player view + fallback

**Files:** Create `lib/app/modules/watch-anime/playback/native_player_view.dart`, `native_playback_controller.dart` (implements `PlaybackSurface`; `VideoPlayerController.networkUrl(url, httpHeaders:, formatHint: VideoFormat.hls)`; 1 s ticker → `updateWatchProgress` / `onPlaybackStateChanged`; completion → `onEpisodeFinished`; resume seek; quality from `HlsMaster`; subtitles via `WebVTTCaptionFile`; speed; skip intro/outro + auto-skip → `noteAutoSkipped`; 8 s first-frame watchdog), `native_player_controls.dart`; modify `watch_anime_view.dart` / `watch_player.dart` to build `NativePlayerView` for a `NativePlan` and `PlayerWebView` for a `WebPlan`, with the overflow "Switch to web player / native player" (this episode only); remove the `SNIFF` probe.
- Test: `test/native_player_test.dart` with a fake `VideoPlayerPlatform` (see `video_player_platform_interface` test helpers; the offline player tests, if any, show the pattern).

- [ ] **Step 1: Failing tests:** init error → web surface active + notice text exactly as spec, preference unchanged (Review Focus 4); no first frame in 8 s (fake async) → same; playing at 100 s of 1400 → `updateWatchProgress(100/1400, positionSeconds: 100)` within 1 s; playhead enters intro with auto-skip on → seek to 176 and `noteAutoSkipped`; completed event → `onEpisodeFinished` once; quality `720p` selected → controller re-created on the variant URI and seeks back to the previous position.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze.
- [ ] **Step 5:** Commit `feat(player): native HLS player with quality, subtitles, skip and fallback`.

### Task 12: Manga home cache on the phone + on-device verification

**Files:** Modify `lib/app/modules/manga_home/controllers/manga_home_controller.dart` (paint `home()` payload from GetStorage box `'manga'` key `manga_home_cache` before the network call; write on success only; empty/failed response never overwrites). Test: extend `test/manga/manga_home_controller_test.dart`.

- [ ] **Step 1: Failing tests:** pre-filled cache → trending/latest populated before the fake API completes; API failure keeps the cached lists; empty API payload does not overwrite.
- [ ] **Step 2–4:** FAIL → implement → PASS + full test + analyze.
- [ ] **Step 5: On device:** release build + install. Play one Sub/Dub episode (native: quality sheet shows 1080p/720p/480p, English subtitles on, skip intro appears around 1:29), one Hindi fireplayer episode (native), one Hindi non-fireplayer server (web), switch Settings → Player → Web player and replay (web). Screenshot each; check `adb logcat` for `FATAL`. Fix anything found.
- [ ] **Step 6:** Commit `feat(manga): the manga home opens from cache`.

### Task 13: Docs

- [ ] Update `CLAUDE.md`: Video Playback (native by default via `video_player`, web player as setting and fallback, `PlaybackResolver`/`PlaybackSurface`), Bottom Navigation unchanged, Home description (one feed, filter pills, billboard). Commit `docs: native player and the new Home`.
