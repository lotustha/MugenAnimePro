# Home redesign: streaming-style layout over one Sub/Dub + Hindi feed — design

Date: 2026-12-02. Asked by the user: "lets go with the netflix homepage style, combined
display of sub dub and [hindi on the] homepage".

This builds on `2026-12-02-unified-home-design.md` (one mixed feed, `All | Sub/Dub |
Hindi` filter, language badges, dual cards, mixed View all, mixed search). **Every
decision there still holds except its non-goal "No restyle of Home beyond the chip row
and the card badge"**, which this document replaces. Where the two disagree on how
Home *looks*, this one wins; on what data Home *shows*, that one wins.

## Why

Home today reads as a stack of red: red wordmark, red chips, red shelf titles, red
poster tints, a small carousel, and a red continue card floating over the content. It
looks like a list of lists instead of a place to pick something to watch. The user
wants the familiar big-streaming-app home: one large featured title up top, then
calm, dense rows of posters, with Sub/Dub and Hindi mixed in the same rows.

## Goals

- Opening Home shows one big featured title (artwork, title, meta, Play, My List),
  then rows.
- Sub/Dub and Hindi share every row by default (`All`), filterable by pills in the
  header, per the unified-home spec.
- Rows are dense posters (about 3.3 per screen width on a phone), quiet headings, and
  red only on actions.
- A "Top 10" row with large rank numerals, from the community trending data that
  already exists.
- "Continue watching" is a row in the page, not a card floating over it.
- Tapping a poster opens a quick preview sheet (Play, My List, More info) instead of
  jumping straight to the detail page.

## Non-goals

- Detail page, watch page, My List page, Manga tab, search page layout, settings: no
  visual change (search gets the unified-home chip row and badges only).
- No new backend endpoints. Everything comes from data Home already loads.
- No autoplaying video previews or trailers.

## Anti-goals (a failure even if it "works")

- Looks like a copy of Netflix: no Netflix name, "N" mark, logo shapes, fonts, sound,
  or its exact copy ("Top 10 in India Today", "Because you watched…" wording,
  its Top 10 badge artwork). Suraj's logo, Poppins/Mulish and Suraj's own words stay.
  The *layout pattern* (billboard + poster rows + top-10 numerals) is generic to
  streaming apps and is fine.
- Home takes longer to show something than today, or scrolls worse (rows must stay
  `ListView.builder`, posters decoded to slot size like today).
- One catalogue being down blanks the billboard or the page.
- A preview sheet that is slower than just opening the detail page.

## Screen

```
┌────────────────────────────────┐
│ (S) Suraj                ⌕     │ transparent over billboard; fades to solid
│ [All] [Sub/Dub] [Hindi] [Categories ▾]   pills, scroll away with page
│ ╭────────────────────────────╮ │
│ │                            │ │ billboard: inset card, radius 14,
│ │        poster artwork      │ │ ~ width × 1.32, capped at 62% of screen
│ │                            │ │ height. Under All: language badge
│ │   Title (Poppins 26, 800)  │ │ centred above title.
│ │  Action · Fantasy · 12 eps │ │
│ │ [ ▶ Play ]   [ + My List ] │ │ Play = white fill, black text; My List =
│ ╰────────────────────────────╯ │ translucent. Swipe for next (max 10),
│        • ● • • •               │ auto-advance 7 s, dots below.
│ Continue watching      See all │
│ [▯▬▬▬][▯▬──][▯───]             │ poster + progress bar + "S1 E4"
│ Top 10 on Suraj this week      │
│ ¹[▯] ²[▯] ³[▯]                 │ outlined numerals, Poppins 900
│ Recently Updated       See all │
│ [▯][▯][▯][▯                    │ 112×160 posters, radius 6, 8 gap
│ Live watch parties             │ (only when ≥1 party is live)
│ People are talking / Downloads │
│ Best this month / Recently     │
│ Added / Cartoon on Suraj /     │
│ Latest Anime Movies /          │
│ Recommended for you            │
└────────────────────────────────┘
```

### Header

- `AppBar` transparent over the billboard with a top scrim (black 60% → 0) so icons
  read on bright art; background fades to `AppColors.background` over the first
  ~120 px of scroll. Left: logo (28) + "Suraj" in white Poppins 18/700 + VIP badge.
  Right: search. Red is no longer used in the header.
- Below it, a pill row (scrolls with the page, not pinned): `All`, `Sub/Dub`,
  `Hindi` (the unified-home `LanguageFilter`), then `Categories ▾` when the filter
  shows Hindi (opens today's `ShowAnimeListWithLinkView`). The old Hindi-only
  `Cartoon` / `Anime` buttons fold into the rows they duplicate ("Cartoon on Suraj",
  and the anime listing via Recently Updated → See all) and are removed.
- Pills: outlined white 40% at rest, selected = white fill with black text. Height 34,
  radius 17, Mulish 14/700. (My call: red pills competed with the Play button; white
  keeps red for actions.)

### Billboard

- Items: unified-home `heroItems` (All → alternate spotlight/Hindi trending, max 10).
- Inset card 16 px from the edges, radius 14, `BoxFit.cover` poster, bottom 55% under a
  gradient to black; content centred: language badge (All only), title (2 lines),
  meta line (`spotlightMeta`: type · episodes · age rating, only fields present),
  then two equal buttons.
- **Play** opens the detail page today (there is no episode chosen yet); label stays
  "Play" because the detail page is where playback starts and it is the convention
  people expect on this layout. (My call.) **My List** toggles
  `LocalStorageService.toggleFavorite`; label flips to "In My List" with a check.
- Swipe between items; auto-advance every 7 s, paused while the user is touching it;
  a dot row below shows position. Keeps the current item when a late catalogue
  arrives (unified-home Review Focus 2).
- Loading: same-size surface card with grey bars (no shimmer animation) so nothing
  reflows when data lands.

### Rows

- One new Home-only row widget (`HomeRow`). Header: Poppins 17/700 white, optional
  "See all" (Mulish 13/600, `textMuted`) on the right; tap targets ≥ 44 px.
- Poster card: 112×160 (phone), 140×200 (medium), 160×228 (expanded), radius 6, gap 8,
  no red tint, no count overlay. One-line title under the poster, Mulish 12/600
  `textMuted` (my call: unlike the reference apps, anime key art often has no English
  title on it). Under All: `LanguageBadge` bottom-left on the poster (unified-home
  spec). Dual cards show both badges.
- `LatestEpisodeContainer` is untouched; other screens keep using it.

### Continue watching

- Replaces both the floating `ContinueWatching` card and the "Watched History" row.
- Items: the in-progress title (`GlobalSettingsProvider.globalMainAnime`, with its
  progress `globalProgressBar` and episode) first, then
  `LocalStorageService.myWatchedHistoryList` (deduped by title, max 15). Card =
  poster + 3 px progress bar under it (only where progress is known) + "E<n>" label.
  A small × on the first card clears it (`clearContinueWatching`), as today.
- Tap: the in-progress card resumes straight into the watch page (today's behaviour);
  history cards open the preview sheet. "See all" opens Watch history.
- Hidden when both sources are empty.

### Top 10

- "Top 10 on Suraj this week" from `bestWeek` (community trending; Hindi-keyed backend,
  so shown under All and Hindi, hidden under Sub/Dub, per the unified-home Shelves
  table). First 10 items, each a poster with its rank drawn to its left as a large
  outlined numeral (Poppins 900, ~110 px tall, 2 px `textMuted` stroke, no fill)
  overlapping the poster's left edge. "Best this week" as a separate row is removed;
  "Best this month" stays as a normal row.

### Preview sheet

- Tapping any Home poster (billboard excluded; it has its own buttons) opens a
  bottom sheet: poster thumb, title, meta line, language badge(s), and buttons
  **Play** (→ detail page) and **My List**, plus a "More info" row (→ detail page).
- Dual cards: instead of one Play, two buttons "Play in Sub/Dub" and "Play in Hindi",
  each opening that catalogue's detail page. This replaces the unified-home spec's
  separate "Watch in" sheet; the copy `Watch in` becomes the sheet's subtitle for dual
  cards.
- No network call to open it (all data is from the card), so it is instant.

### Unchanged sections, restyled headers

Live watch parties (hidden while loading and when nothing is live; the Join / View
all circles move to the end of the row when shown), People are talking, Downloads,
Best this month, Recently Added, Cartoon on Suraj, Latest Anime Movies,
Recommended for you: same data and visibility rules as the unified-home Shelves table,
rendered with `HomeRow` or, for the non-poster sections (comments, downloads, parties),
just the new header style.

### Order

Billboard → Continue watching → Top 10 → Recently Updated → Live watch parties →
People are talking → Downloads → Best this month → Recently Added → Cartoon on Suraj →
Latest Anime Movies → Recommended for you. (My call: what you were doing, then what's
hot, then what's new, then community, then the catalogue.)

## Colour and type

| Role | Value |
|---|---|
| Page | `AppColors.background` #0A0A0A |
| Cards / placeholders | `AppColors.surface` #161616 |
| Headings, titles | `AppColors.text` #F5F5F5 |
| Secondary text | `AppColors.textMuted` #A3A3A3 |
| Primary action (Play) | white #FFFFFF with black text |
| Accent (progress, selected focus, Hindi badge) | `AppColors.brand` #E50914 |

Type: Poppins (display: billboard title, row headings, numerals), Mulish (everything
else), as today.

**Open for the user:** `AppColors.brand` is #E50914, the exact Netflix red. With a
Netflix-style layout that makes Suraj easier to mistake for a copy (and Play Store
review looks at that). Recommendation: shift the brand red to an orange-leaning
"sun" red such as #F2412B, which fits the Suraj (sun) logo. Not part of this plan
unless the user says so — it is a one-line palette change.

## Approaches considered

- **A. Billboard as an inset card + poster rows + preview sheet** — chosen. Closest
  to the current mobile streaming pattern the user asked for, keeps posters
  readable (anime art is portrait), and the preview sheet absorbs the dual-card
  "Watch in" choice.
- **B. Full-bleed billboard (artwork behind the header to the screen edges)** —
  close second; looks great on landscape key art, but most of our art is portrait
  posters, which crop badly to full-bleed at phone width.
- **C. Restyle only (keep carousel and current row widget, change colours and type)**
  — cheapest, but doesn't deliver the layout the user asked for.

## Left to the builder

- Exact animation curves, the scrim stop values, dot styling.
- Whether `HomeRow` and the Top 10 row share a base widget.
- Test structure.
