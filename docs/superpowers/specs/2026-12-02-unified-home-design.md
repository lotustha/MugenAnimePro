# One Home for Sub/Dub and Hindi — design

Date: 2026-12-02. Approach chosen by the user: **A — one mixed Home with filter chips**.

## Why

Today the `Sub/Dub | Hindi` chips at the top of Home (`LanguageModeBar`) swap the
whole page between two catalogues, and the choice is remembered. People who never
tap the chip never see the other catalogue. The user wants both catalogues on one
screen, with Sub/Dub and Hindi shown as chips.

## Goals

- One Home that shows titles from both catalogues (anikoto Sub/Dub and hindianime)
  in the same shelves.
- A chip row `All | Sub/Dub | Hindi` filters that same screen instantly — no reload.
  Default **All**.
- Every card says which language it is in, so mixing never confuses.
- Search and "View all" follow the same chips.

## Non-goals

- No change to the detail page, watch page, My List, history, downloads, watch
  party or the Manga tab. They already route by the item's own `source` tag
  (`Catalogue.sourceFor`).
- No restyle of Home beyond the chip row and the card badge. Brand red, dark
  background, Mulish and the existing shelf/card components stay.

## Anti-goals (a failure even if it "works")

- Home takes longer to show something than today.
- One catalogue being down blanks or errors the whole page.
- Badges so loud the posters stop being the thing you look at.

## How it works today (relevant parts)

- `Catalogue` (`lib/app/data/sources/catalogue.dart`) holds a persisted global
  `LanguageMode` (`anime` key `'sub'`, `hindi`) and `source` = the catalogue for that
  mode. Items carry a `source` tag (`SmallAnimeDetail.withSource`), and
  `sourceFor(item)` routes any item to its own catalogue.
- `HiAnimeHomeController` loads `_catalogue.source.home()` and rebuilds on mode
  switch; it caches the home lists in GetStorage (`_loadCachedAnime`).
- `HomeFeed` rows: anikoto = `[spotlight, recent-episodes, recent-added, []]`;
  hindi = `[trending, latest, cartoon/new, movies]` (same 4-row shape).
- `CustomSlider` (`views/customSlider.dart`) lays out Home: `LanguageModeBar`, the
  Hindi-only `Cartoon / Anime / Categories` buttons, party shelf, hero carousel,
  "People are talking" (Hindi-keyed), downloads, Watched History, "Best this
  week/month" (Hindi-keyed), Recently Updated, "Cartoon on Suraj" / "Recently
  Added", "Latest Anime Movies" — several gated on `Catalogue.isHindi`.
- `ViewMoreController` and the search controller call `Catalogue.source` — the
  global mode.

## Design

### The filter

- New persisted filter `HomeFilter { all, subDub, hindi }`, default `all`, stored
  under a new GetStorage key. The old `catalogueLanguageMode` key is ignored, so
  every existing user lands on All once (my call: the point is that people see both).
- The chip row replaces `LanguageModeBar` in the same spot: `All`, `Sub/Dub`,
  `Hindi`. Selected chip filled brand red, others outlined — the existing chip look.
- Switching the filter only re-filters lists already in memory. No request.

### Loading

- Home loads **both** catalogues' `home()` in parallel. Each catalogue's shelves
  render as soon as its own response (or its cache) arrives; the page never waits
  for the slower one.
- Each catalogue is cached separately (two cache entries), so a cold start shows
  both from cache immediately, as today.
- A catalogue that fails contributes nothing; its shelves hide. No error banner
  unless **both** fail with nothing cached (then today's error state).

### Shelves

| Shelf | All | Sub/Dub | Hindi |
|---|---|---|---|
| Hero carousel | spotlight + Hindi trending, alternating, max 10 | spotlight | Hindi trending |
| Cartoon / Anime / Categories buttons | shown (they open Hindi listings) | hidden | shown |
| Party, Downloads, Watched History | unchanged | unchanged | unchanged |
| People are talking, Best this week, Best this month | shown (Hindi-keyed backend) | hidden | shown |
| Recently Updated | anikoto recent-episodes + Hindi latest, alternating | anikoto | Hindi |
| Recently Added | anikoto recent-added | shown | hidden |
| Cartoon on Suraj | Hindi cartoon | hidden | shown |
| Latest Anime Movies | Hindi movies | hidden | shown |

"Alternating" = take one from each list in turn (A, H, A, H…), continuing with the
longer list when one runs out. There are no shared timestamps across the two APIs,
so this is the fair merge.

### Language badge on cards

- Under **All**, every poster card and hero slide shows a small pill at its
  bottom-left: `Sub/Dub` (dark neutral pill, white text) or `Hindi` (brand-red pill,
  white text). ~10–11sp, radius 4, on the poster's existing bottom scrim.
- Under Sub/Dub or Hindi the badge is hidden — every card is the same language, so
  it is noise (my call).
- Badge text comes from the item's `source` tag; untagged items use
  `catalogueIdOf(detailUrl)`.
- Badges also appear on search results and "View all" lists when those are under All.

### Same title in both catalogues

- Within one shelf, cards whose normalised titles match (lowercase, punctuation and
  "season/part" words stripped, whitespace collapsed) collapse into one card with
  both badges. Tapping it opens a small sheet: "Watch in — Sub/Dub / Hindi"; each
  choice opens that catalogue's detail page. Only exact normalised matches merge;
  no fuzzy matching (a wrong merge is worse than a duplicate).

### View all

- Each shelf knows its own catalogue(s). A single-catalogue shelf opens that
  catalogue's listing, as today (`sourceById` instead of the global `source`).
- A mixed shelf (Recently Updated under All) opens its listing with the chip row at
  the top (`All | Sub/Dub | Hindi`, starting on All), paging both catalogues and
  alternating each page's results.

### Search

- Search queries both catalogues in parallel and shows the same chip row on the
  results (starting from the Home filter). Under All, results alternate with badges.
- Genre/filter options: each catalogue keeps its own mapping (anikoto via
  `anikotoGenreFromFilter`, Hindi via `filterList`). Under All a filter applies to
  each catalogue that supports it; a catalogue that can't apply it is left out of
  that search rather than returning unfiltered results.
- One catalogue failing still shows the other's results.

### Code shape

- `Catalogue` loses the global mode (`mode`, `setMode`, `isHindi`, `source`); it
  keeps `sourceById`, `sourceFor`, `sourceForDetailUrl`. A small `HomeFilter`
  service owns the persisted filter. Pure helpers (alternate-merge, title
  normalise, dedupe-into-dual-cards, shelf visibility per filter) live in one file
  with unit tests.
- `HiAnimeHomeController` holds both feeds and exposes filtered lists per shelf.
- `WatchAnimeController.isHindi` (hard-coded `true`) is untouched.

### Builder questions settled (my calls)

- **Mixed "View all" paging:** one page cursor per catalogue. Each "load more"
  fetches the next page of every catalogue still in play (in parallel) and
  alternates the two batches. A catalogue that returns an empty page is finished;
  the list ends when both are. Page sizes may differ — alternation just continues
  with the longer batch. No dedupe in listings. The listing's chips re-filter what
  is already loaded (no refetch); scrolling further keeps fetching only the
  catalogues the chip allows.
- **Hindi-keyed shelves under All** (People are talking, Best this week/month) are
  Hindi-only and stay shown under All, intentionally: they are the community's
  shelves. Their cards carry the `Hindi` badge like every other card under All.
- **Search filters under All:** a filter is sent to each catalogue that can map it.
  If only one catalogue can, results come from that one, and a one-line note above
  the results says so ("Only Hindi results match this filter"). The filter UI itself
  is unchanged.
- **Manga:** the Manga tab uses `MangaHomeView` and never reads `HomeFilter`.
  `CustomSlider`'s `isManga` branches keep their current behaviour; no manga code
  changes.
- **Late second catalogue:** on a cold start with no cache, the first catalogue
  renders alone; when the second arrives, shelves re-merge (a one-time reflow during
  load). The hero carousel keeps the slide the viewer is on. With cache (the normal
  case) both are present from the first frame, so nothing reflows.
- **Dedupe scope:** Home shelves only. The hero, search and "View all" show
  duplicates as separate cards with their own badge, so the dual-card sheet exists
  only on Home shelves.
- **My List, history, downloads:** not filtered by the chips.

## Approaches considered

- **A. One mixed Home with filter chips** — chosen. Fits "both on one screen", keeps
  the chips, and stops Hindi being invisible to people who never tap. Costs two home
  requests per open and merge logic.
- **B. One screen, two halves** (Sub/Dub block, then Hindi block) — rejected: a very
  long page with Hindi still below the fold; today's two pages stacked.
- **C. Chips on every shelf** — rejected: more taps and an inconsistent mix of
  languages across shelves.

## Left to the builder

- Exact chip and badge widget code, matching existing tokens in `AppColors`.
- Cache key names, the dual-card sheet's layout, test structure.
