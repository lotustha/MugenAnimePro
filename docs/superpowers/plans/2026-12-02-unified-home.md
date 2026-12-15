# One Home for Sub/Dub and Hindi — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Home shows both catalogues (anikoto Sub/Dub + hindianime) in the same shelves, filtered instantly by an `All | Sub/Dub | Hindi` chip row, with a language badge on every card under All; search and "View all" follow the chips.

**Architecture:** The global `LanguageMode` on `Catalogue` goes away; a persisted `HomeFilter` service replaces it. Pure merge/filter helpers (alternate-merge, title normalise, dual-card dedupe, shelf visibility) live in one tested file. `HiAnimeHomeController` holds both feeds and exposes per-shelf filtered lists; view-more and search fan out to both catalogues.

**Tech Stack:** Flutter, GetX, GetStorage, Dio (existing). No new packages.

**Spec:** `docs/superpowers/specs/2026-12-02-unified-home-design.md` — read it; every table and "my call" there is binding.

## Global Constraints

- Branch `feat/unified-home`, created from `feat/manga`, in worktree `D:\surajanime-home` (already created and checked out). Never touch `D:\surajanime` or `D:\surajanime-manga`.
- GetX MVC module layout; `fenix: true` on controllers; never edit `lib/generated/locales.g.dart`; never import from `lib_refrence/`.
- `flutter analyze` must not exceed the branch baseline (124 issues at plan time — re-measure at Task 1 start and record it); full `flutter test` green before every commit.
- Revert pub-get churn in `linux/ macos/ windows/` generated plugin files; never commit it.
- Filter values and copy exactly: chips `All`, `Sub/Dub`, `Hindi`; badges `Sub/Dub`, `Hindi`; dual sheet title `Watch in`; search note `Only Hindi results match this filter` / `Only Sub/Dub results match this filter`.
- Default filter `all`; new GetStorage key `homeLanguageFilter`; the old `catalogueLanguageMode` key is ignored, not migrated.
- Badge: only under All; Sub/Dub pill = dark neutral background, white text; Hindi pill = `AppColors.brand`, white text; ~10–11sp, radius 4, bottom-left of poster.
- Manga tab and `isManga` code paths are unchanged and never read `HomeFilter`.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. Anikoto down (or slow) while Hindi works, and the reverse → the working catalogue's shelves render; no error state; the dead one's shelves hide. Test in Task 3.
2. Cold start with no cache, second catalogue arrives late → shelves re-merge once; the hero keeps the viewer's current slide. Test in Task 3 (controller) — slide retention checked in Task 4 widget test.
3. A NooN-era item with empty `source` (e.g. from cache written before this change) → badge and routing fall back to `catalogueIdOf(detailUrl)`, never crash. Test in Task 2.
4. Mixed "View all" where one catalogue ends early or returns a short page → list keeps paging the other; ends only when both return empty. Test in Task 5.
5. Search under All with a genre only one catalogue can map → results come from that one with the note; the other catalogue is not queried unfiltered. Test in Task 6.

---

### Task 1: Branch, HomeFilter service, retire the global mode

**Files:**
- Create: `lib/app/data/sources/home_filter.dart`
- Modify: `lib/app/data/sources/catalogue.dart` (remove `LanguageMode`, `mode`, `setMode`, `isHindi`, `source`, `_kModeKey`; keep `sourceById`, `sourceFor`, `sourceForDetailUrl`, `catalogueIdOf`)
- Modify: `lib/bindings/initial_bindings.dart` (register `HomeFilter` permanent, next to `Catalogue`)
- Modify: every compile break from the removal — expected: `HiAnimeHome/controllers/hi_anime_home_controller.dart`, `views/customSlider.dart`, `views/language_mode_bar.dart` (delete the file), `view-more/controllers/view_more_controller.dart`, `search/controllers/search_controller.dart`. In this task make them compile with the **narrowest** change: they read `Get.find<HomeFilter>()` and pick `sourceById(CatalogueId.anikoto)` when the filter is `subDub`, else Hindi (temporary; Tasks 3–6 replace it). `customSlider.dart` `isHindi` gates become `HomeFilter.showsHindi`.
- Test: `test/home_filter_test.dart`; update `test/catalogue_routing_test.dart` for the removed API.

**Interfaces — Produces:**
- `enum LanguageFilter { all, subDub, hindi }` with `String get label` (`All`, `Sub/Dub`, `Hindi`) and `bool allows(CatalogueId id)` (all → true; subDub → anikoto; hindi → hindi).
- `class HomeFilter extends GetxService { HomeFilter({GetStorage? box}); final Rx<LanguageFilter> filter; void set(LanguageFilter f); bool get showsHindi; bool get showsSubDub; }` — persisted under `homeLanguageFilter`, default `all`.

- [ ] **Step 1:** Record the analyze baseline (worktree and branch already exist).
- [ ] **Step 2: Write failing tests** — `home_filter_test.dart`: default is `all` on an empty box; `set(hindi)` persists and a fresh `HomeFilter` over the same box reads `hindi`; a box holding only `catalogueLanguageMode: 'hindi'` still yields `all`; `allows` truth table for all 3×2 cases; labels exact.
- [ ] **Step 3:** Run `flutter test test/home_filter_test.dart` → FAIL (missing file).
- [ ] **Step 4:** Implement `home_filter.dart`; remove the mode from `Catalogue`; delete `language_mode_bar.dart`; fix compile breaks as listed.
- [ ] **Step 5:** `flutter test` (full) + `flutter analyze` → green, ≤ baseline.
- [ ] **Step 6:** Commit `refactor(home): a HomeFilter replaces the global language mode`.

### Task 2: Pure merge / dedupe / badge helpers

**Files:**
- Create: `lib/app/data/sources/mixed_feed.dart`
- Test: `test/mixed_feed_test.dart`

**Interfaces — Produces:**
- `List<T> alternate<T>(List<T> a, List<T> b, {int? max})` — a0,b0,a1,b1…, continues with the longer list, truncates to `max`.
- `String normaliseTitle(String title)` — lowercase, replace non-alphanumerics with spaces, remove the whole words `season` and `part`, collapse whitespace, trim.
- `class MixedCard { final SmallAnimeDetail primary; final SmallAnimeDetail? other; bool get isDual; Set<CatalogueId> get languages; }`
- `List<MixedCard> dedupeDual(List<SmallAnimeDetail> items)` — first occurrence wins position; a later item from the **other** catalogue with an equal `normaliseTitle` becomes its `other`; same-catalogue repeats are dropped.
- `CatalogueId catalogueOfItem(SmallAnimeDetail item)` — `item.sourceId` when `source` non-empty, else `catalogueIdOf(item.detailUrl)`.
- `List<SmallAnimeDetail> filterItems(List<SmallAnimeDetail> items, LanguageFilter f)`.

- [ ] **Step 1: Write failing tests** — `alternate([a1,a2,a3],[b1])` → `[a1,b1,a2,a3]`; `alternate` with `max: 3`; `alternate([], b)` → `b`; `normaliseTitle('Naruto: Shippuden!')` == `normaliseTitle('naruto shippuden')`; `normaliseTitle('Solo Leveling Season 2')` == `normaliseTitle('Solo Leveling 2')`; `dedupeDual` merges anikoto "Naruto Shippuden" + hindi "Naruto: Shippuden" into one dual card at the first one's index with `languages == {anikoto, hindi}`; does **not** merge "Naruto" with "Naruto Shippuden"; drops a same-catalogue duplicate; `catalogueOfItem` on `source: ''`, `detailUrl: '/series/x/'` → hindi and on `detailUrl: 'x-9ebd7'` → anikoto (Review Focus 3); `filterItems` per filter.
- [ ] **Step 2:** `flutter test test/mixed_feed_test.dart` → FAIL.
- [ ] **Step 3:** Implement `mixed_feed.dart`.
- [ ] **Step 4:** Test → PASS; analyze ≤ baseline.
- [ ] **Step 5:** Commit `feat(home): helpers to mix, dedupe and filter two catalogues`.

### Task 3: Home controller loads both catalogues

**Files:**
- Modify: `lib/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart`
- Test: `test/home_mixed_controller_test.dart`

**Interfaces — Consumes:** `HomeFilter`, `mixed_feed.dart` (Task 2), `Catalogue.sourceById`, `CatalogueSource.home()` (rows: anikoto `[spotlight, recentEpisodes, recentAdded, []]`, hindi `[trending, latest, cartoon, movies]`).

**Interfaces — Produces** (replaces `trending/latest/newlyAdded/upcoming` and `switchLanguage`):
- Raw per-catalogue state: `final RxList<SmallAnimeDetail> subHero, subRecent, subAdded, hinHero, hinRecent, hinCartoon, hinMovies;`
- `List<SmallAnimeDetail> get heroItems` — by filter: all → `alternate(subHero, hinHero, max: 10)`; subDub → subHero; hindi → hinHero.
- `List<MixedCard> get recentlyUpdated` — all → `dedupeDual(alternate(subRecent, hinRecent))`; single filter → that list wrapped as single cards.
- `List<MixedCard> get recentlyAdded` (sub only), `cartoon` (hindi only), `movies` (hindi only) — empty when the filter excludes them.
- `bool get showHindiShelves` (= `HomeFilter.showsHindi`) for Best/People/Cartoon-buttons.
- `Future<void> refreshHome()` — loads both catalogues in parallel; each assigns its own lists as soon as its future completes; a throwing catalogue leaves its lists as they were (cached) and never throws out of `refreshHome`.
- Cache: two GetStorage entries `homeFeed_anikoto`, `homeFeed_hindi` (each the 4 rows as JSON), read in `onInit` before the network call; written per catalogue on success.

- [ ] **Step 1: Write failing tests** with fake `CatalogueSource`s (subclass/implement the interface; see `test/catalogue_routing_test.dart` for how sources are faked) and an in-memory GetStorage:
  - both succeed → under `all`, `heroItems` alternates and is ≤ 10; under `hindi` equals hindi trending; under `subDub` equals spotlight; switching the filter changes the getters with **no** new `home()` call (count calls).
  - anikoto throws, hindi succeeds → hindi shelves populated, sub lists empty, no exception (Review Focus 1); and the reverse.
  - hindi completes, anikoto completes later (Completer) → after the first, `recentlyUpdated` holds hindi only; after the second, it is the alternate-merge (Review Focus 2).
  - cache: a box pre-filled with both `homeFeed_*` entries → getters populated before any `home()` completes.
  - `recentlyUpdated` under all collapses a cross-catalogue duplicate into one dual card.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement; delete `switchLanguage` and the old four lists/keys (update the in-file callers; views are Task 4).
- [ ] **Step 4:** `flutter test` (full) + analyze → green. (Views may still reference old names — keep the app compiling by updating `customSlider.dart` reads to the new getters minimally; the visual work is Task 4.)
- [ ] **Step 5:** Commit `feat(home): load Sub/Dub and Hindi together, filter in memory`.

### Task 4: Home UI — chip row, badges, dual-card sheet, shelf visibility

**Files:**
- Create: `lib/app/modules/HiAnimeHome/views/language_filter_bar.dart` (chip row, in `LanguageModeBar`'s old spot)
- Create: `lib/widget/language_badge.dart` (`LanguageBadge(CatalogueId id)`) and `lib/widget/watch_in_sheet.dart` (`Future<void> showWatchInSheet(MixedCard card)`)
- Modify: `lib/app/modules/HiAnimeHome/views/customSlider.dart` (shelf order and visibility per the spec's Shelves table; `MyCarousel` slides show `LanguageBadge` under All; keep the current slide when `heroItems` grows)
- Modify: `lib/widget/latestEpisodeContainer.dart` — accept `List<MixedCard>` (add a `cards` parameter; keep `animeList` for existing callers in `anime_detail_view.dart`, `home_best_shelf.dart`), draw `LanguageBadge`(s) bottom-left on the poster `Stack` when `showBadges` is true; a dual card's tap calls `showWatchInSheet`, a single card keeps today's navigation.
- Modify: `lib/app/modules/HiAnimeHome/views/home_best_shelf.dart` — badges (`Hindi`) when filter is all.
- Test: `test/home_unified_view_test.dart`

**Interfaces — Consumes:** Task 1 `HomeFilter`/`LanguageFilter`, Task 2 `MixedCard`/`catalogueOfItem`, Task 3 controller getters.
- `showWatchInSheet` lists `Sub/Dub` then `Hindi`; each opens that item's detail page via the same navigation today's card uses (`Catalogue.sourceFor` routes by the item).

- [ ] **Step 1: Write failing widget tests** (pump `CustomSlider` with a controller fed by fake sources, as in Task 3): chips render `All`, `Sub/Dub`, `Hindi` with All selected; tapping `Hindi` hides "Recently Added" and shows "Cartoon on Suraj", tapping `Sub/Dub` hides "Best this week", "People are talking" and the Cartoon/Anime/Categories buttons; under All a card shows a `Hindi` or `Sub/Dub` badge and under `Hindi` no badge is found; a dual card shows both badges and tapping it shows `Watch in` with two options; tapping the `Hindi` option navigates to the hindi item's detail route; the hero keeps the same current item when the anikoto feed arrives after the hindi one (Review Focus 2).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter test` (full) + analyze → green.
- [ ] **Step 5:** Commit `feat(home): one Home with All / Sub/Dub / Hindi chips and language badges`.

### Task 5: "View all" for single and mixed shelves

**Files:**
- Modify: `lib/app/modules/view-more/controllers/view_more_controller.dart`, `lib/app/modules/view-more/views/*.dart`
- Modify: callers in `customSlider.dart` / `latestEpisodeContainer.dart` that build `ViewMoreView` arguments
- Test: `test/view_more_mixed_test.dart`

**Interfaces — Produces:**
- `ViewMoreArgs { String title; Map<CatalogueId, String> apis; bool isManga; }` — passed as `Get.arguments`; the controller still accepts the legacy `[title, api, isManga]` list (one api, catalogue = `catalogueIdOf`-style guess: Hindi) for untouched callers.
- Single-catalogue: unchanged behaviour via `sourceById(id).browse(api, page)`.
- Mixed (two apis): per-catalogue page cursor and `done` flag; `loadMore()` fetches the next page of every not-done catalogue the current listing chip allows, in parallel, appends `alternate(batchA, batchB)`; a catalogue returning an empty page is done; `hasMore` false when every allowed catalogue is done. Listing chips (`All | Sub/Dub | Hindi`, start `All`) re-filter loaded items with `filterItems`, no refetch. Badges under All.

- [ ] **Step 1: Write failing tests** with fake sources: mixed list page 1 alternates; anikoto returns empty on page 2 while hindi has pages 2–3 → loadMore keeps fetching hindi only and `hasMore` turns false only after hindi's empty page (Review Focus 4); short page (anikoto 5 items, hindi 20) alternates then continues with hindi; switching chip to `Hindi` filters without a `browse` call; legacy list args still load a single catalogue.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement; Recently Updated's "View all" passes both apis (`viewMore(HomeShelf.recentlyUpdated)` from each source) under All, one api otherwise.
- [ ] **Step 4:** `flutter test` (full) + analyze → green.
- [ ] **Step 5:** Commit `feat(home): View all pages both catalogues for mixed shelves`.

### Task 6: Search across both catalogues

**Files:**
- Modify: `lib/app/data/sources/catalogue_source.dart` (add `String? searchFilterFor(String genreSlug)` to the interface), `anikoto_source.dart` (returns `'genres=<slug>'`), `hindi_anime_source.dart` (returns `'/category/genre/<slug>'`); either returns null for a slug it can't map — decide mapping from what each source accepts today (`anikotoGenreFromFilter`, the search controller's `'/category/genre/$genreId'`).
- Modify: `lib/app/modules/search/controllers/search_controller.dart`, `lib/app/modules/search/views/search_view.dart` (chip row on results, start from `HomeFilter` value; note line; badges under All)
- Test: `test/search_mixed_test.dart`

**Interfaces — Produces:** search keeps a genre **slug** (not a source-specific path); per catalogue allowed by the chip and with non-null `searchFilterFor` (or no genre selected), call `search(query, filterList: <that source's filter>, page:)` in parallel; alternate results; a throwing catalogue contributes nothing; `RxString note` = the exact copy from Global Constraints when a genre is selected and exactly one catalogue can map it, else empty.

- [ ] **Step 1: Write failing tests**: query under All hits both fakes and alternates; anikoto throws → hindi results still shown; genre mappable only by hindi → anikoto `search` never called and `note == 'Only Hindi results match this filter'` (Review Focus 5); chip `Sub/Dub` → only anikoto called; paging page 2 continues per catalogue like Task 5's rule (empty page = done).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter test` (full) + analyze → green; `flutter build apk --debug` once (not concurrently with tests).
- [ ] **Step 5:** Commit `feat(search): search Sub/Dub and Hindi together`.
