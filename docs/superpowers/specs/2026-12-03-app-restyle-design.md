# Restyle the rest of the app to the new Home language — design

Date: 2026-12-03. Asked by the user: "complete redesign", goal "full app", after the Home
redesign (`2026-12-02-home-redesign-design.md`) landed. The modern player overlay is
specced separately (`2026-12-03-modern-player-ui-design.md`) and is not repeated here.

Surveyed on the real phone (RZCY308GP1A, 1080×2340) for Home, preview sheet, detail page,
watch page, My List, Manga tab and search; the rest from code.

## Why

Home now reads as a calm streaming app: near-black page, white Play, quiet Poppins
headings, posters doing the talking, red only where you act. One tap away, the app is
still the NooN-era look: the detail page has red app-bar icons, a red-to-pink gradient
pill Play button with a glow, red genre text and red icons on every card; the watch page
has filled red server chips, a red-tinted download card, red section icons, a red
episode-count bubble and a red padlock on every episode row; My List opens on a
full-screen red gradient; search sits on an animated navy gradient with a red-outlined
field; settings and View all carry their own gradients and glass cards. Every screen
uses a different header, card, chip and button. The result is that leaving Home feels
like leaving the app.

## Goals

- Every screen uses the Home palette and type (table below) and the same handful of
  shared parts: one page app bar, one section header, one primary/secondary button
  pair, one pill, one card, one list row, one sheet, one poster card, one empty state.
- Red appears only on: the primary action when it is not the white Play (e.g.
  "Start watching" is white; destructive confirms use `danger`), progress (bars,
  played episode marker, reading progress), the currently playing/reading item marker,
  the selected bottom-nav item, and the Hindi language badge. Nothing decorative is red.
- Detail page reads like the Home billboard grown up: big art, title, meta, language
  badge, white Play + My List, then calm sections.
- Watch page below the player is one clean column: now-playing title block, server
  pills, a compact action strip, then the episode list with quiet rows.
- No screen keeps a full-page coloured gradient or animated background.

## Non-goals

- **Restyle only.** Data, endpoints, navigation, ads/VIP/unlock rules, download logic,
  rating/comment behaviour, party behaviour: unchanged. Where a screen shows a thing
  today, it still shows it; where it hides it, it still hides it.
- No new backend endpoints, no new data fields.
- The player overlay (controls, gestures, its sheets) — owned by the player spec. This
  spec stops at the player's edges.
- No brand colour change: `AppColors.brand` stays #E50914 (the Home spec's open question
  still stands; it's a one-line change if the user decides).
- No change to Home beyond the bottom nav bar (below), which is shared.
- Login / onboarding: they don't clash badly enough to justify the risk; only their
  buttons pick up the shared button style if it is a drop-in swap.

## Anti-goals (a failure even if it "works")

- Looks like a copy of Netflix (same rule as the Home spec: no name, mark, fonts, exact
  copy; the layout patterns are generic).
- A behaviour change hiding inside a restyle (e.g. a tap target that now does something
  else, a hidden row that now shows, an unlock path that moves).
- Losing the existing contrast fixes: rating stars and comments stay on a surface we
  control, never over artwork.
- Any screen scrolls worse than today (lists stay builders; no `BackdropFilter`, no
  animated gradients; images decoded at slot size).
- Content hidden under the bottom nav or the status bar.

## Colour and type (from the Home spec, extended)

| Role | Value |
|---|---|
| Page | `AppColors.background` #0A0A0A |
| Cards, list groups, pills at rest (filled variant) | `AppColors.surface` #161616 |
| Sheets, dialogs, menus | `AppColors.surfaceElevated` #1F1F1F |
| Separators, card outlines (only where needed) | `AppColors.border` #2A2A2A |
| Headings, titles, icons in app bars | `AppColors.text` #F5F5F5 |
| Secondary text, row icons, chevrons | `AppColors.textMuted` #A3A3A3 |
| Disabled, hints, locked padlock | `AppColors.textFaint` #6B6B6B |
| Primary action | white #FFFFFF, black text (`HomePlayButton` look) |
| Secondary action | white 20% fill, white text (`HomeMyListButton` look) |
| Accent (progress, now-playing marker, selected nav, Hindi badge) | `AppColors.brand` |
| VIP, ratings | `AppColors.gold` (unchanged) |
| Watch party | `AppColors.partyAccent` (icon only, not fills) |
| Filler marker | `AppColors.warning` text/outline only (unchanged meaning) |
| Destructive (delete, leave party, clear all) | `AppColors.danger` text |

Type: Poppins for page titles (20/700), section headers (17/700, = `HomeRowHeader`),
detail title (26/800) and big numbers; Mulish for everything else: body 14/500,
row title 15/600, row subtitle 13/500 `textMuted`, pill 14/700, button 15/700,
caption 12/600.

Spacing: page gutter 16 (20 on tablet, as `HomeRow`), section gap 24, card padding 16,
card radius 12, poster radius 6, pill radius 17, button radius 8, sheet top radius 16.

## Shared components to extract

All under `lib/widget/ui/` (new folder), promoted from the Home widgets where they
already exist; Home switches to the promoted versions so there is one copy.

| Component | Source / spec |
|---|---|
| `SectionHeader(title, {onSeeAll, trailing})` | Promote `HomeRowHeader`. Poppins 17/700; optional "See all" Mulish 13/600 `textMuted`; optional trailing widget (e.g. sort button). ≥44 px tap targets. |
| `PrimaryButton` / `SecondaryButton` | Promote `HomePlayButton` / `HomeMyListButton` styling into generic buttons (`icon`, `label`, `onPressed`, `expand`). Height 44, radius 8. `HomeMyListButton` stays as a thin wrapper over `SecondaryButton`. A `compact` variant (height 36, Mulish 13/700) for card actions. |
| `FilterPill` | Exists in `lib/widget/filter_pill.dart`. Add a `filled` variant (rest = `surface` fill, no outline) for dense rows on surface backgrounds, and an optional `leading` icon. Selected stays white fill + black text. Used for: language filter, server chips, seasons, Filler / Auto skip toggles, manga genres, downloads filters, sort choice. |
| `PageAppBar(title, {actions, leading})` | Solid `background`, no gradient, no glass, 56 tall, back arrow `arrow_back_rounded` white, title Poppins 20/700 left-aligned (not centred), action icons white 24 in 48 targets. Optional `transparentUntilScroll` (Home header behaviour, reused by detail pages). Status bar area always painted by the bar (fixes the bleed seen on detail). |
| `SurfaceCard(child, {onTap, padding})` | `surface`, radius 12, no border, no shadow, padding 16. Replaces `GlassmorphicContainer`, `_buildGlassContainer`, `GlassInfoCard` look, `_EngagementCard`. |
| `AppListRow` | 56 tall (64 with subtitle). Leading icon 22 `textMuted` (or 40 thumb), title Mulish 15/600 `text`, subtitle 13/500 `textMuted`, trailing chevron/switch/value. Grouped rows sit in one `SurfaceCard` with 1 px `border` dividers inset 52. Used by settings, watch-page action strip fallbacks, history, downloads, comments-entry rows. |
| `AppSheet.show(context, {title, child})` | `surfaceElevated`, top radius 16, 4×36 drag handle `textFaint`, optional title Poppins 17/700, rows `AppListRow`. Matches the player-spec sheets and the Home preview sheet. Comments sheet, readlist sheet, download picker, long-press menus use it. |
| `PosterCard` / `PosterGrid` | Promote `HomePosterCard` (radius 6, title under, `LanguageBadge` when the list mixes catalogues). `PosterGrid` = 3 columns on phone (4 medium, 6 expanded), aspect 0.70 for the image, gap 8/16. Replaces the look of `lib/widget/small_anime_list_grid_view.dart` (keep the class name and API; restyle inside). |
| `EmptyState(icon, title, {body, action})` | Centred, icon 48 `textFaint`, title Poppins 17/700, body Mulish 14 `textMuted`, optional `SecondaryButton`. Used by My List, history, downloads, search no-results, manga history. |
| `MetaLine(parts)` | "2024 · TV · 24 eps · 16+" Mulish 13/600 `textMuted`, skips empty parts. Reuses `spotlightMeta` logic. Capitalise the type ("Series", not "series" as the preview sheet shows today). |

`GenreListWidget` restyle: genres become plain `textMuted` text joined by " · " in the
detail hero (no red), and `FilterPill`s in the info section where they are tappable.

## 1. Anime detail page (`AnimeDetail/views/anime_detail_view.dart`)

Highest traffic after Home. Today: red app-bar icons, inset poster card with title
over it, red genre text, gradient red pill Play with glow, outlined My List, then glass
cards (rating, comments, seasons/eps, synopsis), then a red "Recommended" heading over
2-up giant posters.

```
┌────────────────────────────────┐
│ ←                        ⌕  🔔 │ transparent, white icons, scrim; turns
│ ╭────────────────────────────╮ │ solid background after ~120 px scroll
│ │                            │ │ hero: inset 16, radius 14, width × 1.32
│ │        poster artwork      │ │ capped at 58% screen height
│ ╰────────────────────────────╯ │ (art only – no text on it)
│ Hindi                          │ LanguageBadge
│ The Bad Guys: Breaking In      │ Poppins 26/800, max 3 lines
│ 2024 · Series · 19 eps · 13+   │ MetaLine
│ Comedy · Heist · Kids          │ genres, textMuted
│ [ ▶ Play            ]          │ PrimaryButton full width (E1 or Resume E4)
│ [ + My List                ] │ SecondaryButton full width
│ ★★★½☆ 3.7 (55)   Rate ›        │ SurfaceCard: rating row
│ Comments · 3          ›        │ same card, divider, preview line
│ Synopsis                       │ SectionHeader
│ How did the Bad Guys break…    │ 4 lines + "More"
│ Seasons                        │ (Hindi only) FilterPill row
│ [Season 1] [Season 2]          │
│ Details                        │ Status / Aired / Studio rows
│ More like this                 │ HomeRow-style poster row (112×160)
└────────────────────────────────┘
```

- **Hero:** keep the inset poster card (Home approach A), but move the title, genres and
  buttons *below* the art onto the page background. Reason seen on the phone: The Bad
  Guys' white key art makes the white title over it unreadable, and no gradient fixes
  every poster. The `dominantColor` background wash goes (it tinted the page red/blue
  depending on art); the page is `background` everywhere.
- **App bar:** `PageAppBar(transparentUntilScroll)`, icons white (search, notification
  bell). The bell keeps its subscribed/unsubscribed state as filled/outlined white, not
  red.
- **Play:** `PrimaryButton` full width, label unchanged from today's logic. **My List:**
  `SecondaryButton`. Season-picker behaviour on Play is unchanged.
- **Rating + comments:** one `SurfaceCard` with two `AppListRow`s. Average stars in
  `gold` (not red), the tap-to-rate stars stay where today's flow puts them but in
  `textFaint` outline → `gold` fill.
- **Seasons / eps counts:** fold into `MetaLine`; the separate card goes. Seasons, if
  more than one, become a `FilterPill` row under a `SectionHeader`.
- **Info chips** (`_infoIconText`: age, quality, sub/dub counts, duration) → `MetaLine`;
  **facts** (`_detailRow`: status, aired, studio) → plain two-column rows (label
  `textMuted`, value `text`), no red icons.
- **Recommended** → "More like this" with `SectionHeader` and the Home poster row
  (`HomeRow` sizing), replacing the 2-up `LatestEpisodeContainer` here only.
- Skeleton (`anime_detail_skeleton.dart`) matches the new layout (art block, three text
  bars, button bar), `surface` blocks, no shimmer.
- Tablet layout keeps side-by-side; same parts.

## 2. Watch page around the player (`watch-anime/views/watch_anime_view.dart`)

Today below the player: filled red server chips in a scroll row, a gold "Ad-free 37:44"
line, a red-tinted "Download this episode" card, an outlined "Start a watch party" card,
a rating + comments card, a Filler / Auto skip / "Ep 2 ⏭" row, red Season chips, an
"Episodes [9]" header with a red bubble, grid/sort buttons, a jump field, and rows with
red padlocks and the show name repeated in every title.

```
┌────────────────────────────────┐
│          16:9 player           │ (player spec)
├────────────────────────────────┤
│ The Bad Guys: Breaking In      │ Poppins 18/700, 2 lines
│ S1 · E1  ·  Hindi   Ad-free 37:44 │ MetaLine + LanguageBadge; ad-free
│                                │ chip right-aligned, gold text
│ Servers                        │ caption 12/600 textMuted
│ (Dub 1) (Dub 2 Hindi) (Dub 3)  │ FilterPill filled; selected = white
│ ┌──────┬──────┬──────┬──────┐  │ action strip: 4 equal icon+label
│ │ ⤓    │ 👥   │ ★ 3.8│ 💬 3 │  │ buttons, 64 tall, icons white,
│ │Download│Party│ Rate │Comments│ labels Mulish 12 textMuted
│ └──────┴──────┴──────┴──────┘  │
│ 💬 Vikas · ye kya hu rha hai…  │ one-line top comment, tap = comments
│ Episodes             ▦  ⇅ Newest│ SectionHeader + trailing
│ [Season 1] [Season 2]  (Filler)(Auto skip) │ FilterPill row, scrolls
│ ⌕ Jump to episode…             │ 40 tall, surface fill, radius 8
│  9  Episode 9            🔒    │ episode rows (below)
│  8  Episode 8            🔒    │
│▌ 1  Episode 1   ▮▮ Playing     │ current: red 3px left bar, surface
└────────────────────────────────┘
```

- **Now-playing block (new presentation of existing data):** show title + "S1 · E1"
  (+ episode title when it differs from "Episode n") + `LanguageBadge`. Today the page
  never says what is playing; this uses only fields the controller already has.
- **Server chips:** `FilterPill(filled)`. Selected = white fill/black text, rest =
  `surface`. The `_TryAnotherServerHint` keeps its logic; restyled as a `textMuted`
  caption with an arrow, not a coloured banner.
- **Ad-free:** small gold-text chip on the meta line (unchanged text and timer).
- **Action strip:** Download, Watch party, Rate, Comments as four equal
  `_ActionTile`s (icon 24 white + Mulish 12 `textMuted` label) in one `SurfaceCard`.
  Download keeps every state of `_DownloadBar` (preparing, progress, done, limit "3 of
  3 left today", not downloadable) — the label becomes the state ("Download", "45%",
  "Saved", "2 left") with progress drawn as a thin red ring around the icon; the long
  explanatory line moves to a `textMuted` caption under the strip only when it matters
  (limit reached / not downloadable). Watch party opens exactly what the card opens;
  icon in `partyAccent`. Rate opens today's rating UI; shows the average in `gold`.
  Comments opens the comments sheet; the one-line top-comment preview stays under the
  strip as an `AppListRow`, and the hide-comments eye stays as its trailing icon.
- **Filler / Auto skip:** `FilterPill`s (Filler selected = white; the filler
  *marker* on rows stays `warning`). The "Ep 2 ⏭" next-episode shortcut stays at the
  right end of that row as a `SecondaryButton(compact)` "Next E2".
- **Episodes header:** `SectionHeader('Episodes', trailing: grid toggle, sort)`;
  count as plain `textMuted` text "9", no red bubble. Sort is a `FilterPill(filled,
  trailing: ▾)`.
- **Episode row** (`episode_card.dart`): 64 tall. Leading episode number Poppins 17/700
  `textMuted` in a 40 px column (instead of the padlock). Title = episode title, or
  "Episode n" — strip a leading show-name prefix when it equals the anime title (the
  phone showed "The Bad Guys: Breaking In 1…" on every row, truncating the only part
  that differs). Trailing status: locked → `lock_rounded` 18 `textFaint`; unlocked →
  nothing; VIP → nothing (the gold crown moves to the header once, "VIP · all
  unlocked"); watched → `check_rounded` 18 `textMuted` and title in `textMuted`;
  filler → small "Filler" caption in `warning`. Current → `surface` fill, 3 px red
  left bar, title `text`, trailing animated-bars icon + "Playing" in red. Same rules as
  today decide each state; only the drawing changes. Grid tiles (`_EpisodeGridTile`)
  follow the same mapping: number big, lock `textFaint`, current = white outline + red
  underline.
- **Two-pane / sideways** layout keeps its structure; the rail uses the same parts.

## 3. My List (bottom tab 2, `SmallAnimeListGrid/views/small_anime_list_grid_view.dart`)

Today: red-to-black full-page gradient, glass app bar "My Anime List" (title visibly
off-centre), a red-numbered profile card, bare "Your anime list is empty." text.

- `PageAppBar('My List', actions: list/grid toggle, downloads, settings)`.
- Profile card → `SurfaceCard` row: avatar 48, name Mulish 16/700, "Profile and
  settings" `textMuted`, two stats (Saved / Watched) Poppins 17/700 **white** numbers
  with `textMuted` labels, chevron.
- Below it, a `FilterPill` row only if it is free: `All · Sub/Dub · Hindi` using the
  item `source` tag already on each saved item (client-side filter of the existing
  list; no new data). Builder's call whether to include — drop it if it complicates
  reordering.
- Grid = `PosterGrid` with badges; list = `AppListRow` with 48×68 thumb. Reorder and
  delete behaviour unchanged; delete confirm dialog uses `surfaceElevated` + `danger`
  text button.
- Empty: `EmptyState(bookmark icon, 'Nothing saved yet', body: 'Tap My List on any
  title to keep it here.', action: 'Browse Home' → switches tab)`.
- Bottom padding = nav height + safe inset, so the last row clears the bar.

## 4. Search (`search/views/search_view.dart`)

Today: animated navy gradient background, glass app bar with a red-outlined search
field, red "Clear All", recent searches as glass cards.

- Plain `background`. App bar holds the field directly: 44 tall, `surface` fill, radius
  8, no outline (focused: 1 px white 40%), search icon `textMuted`, hint "Search anime"
  `textFaint`, clear ×.
- Under it the unified-home `FilterPill` row (`All · Sub/Dub · Hindi`), already in the
  unified-home spec — keep.
- Recent searches: `SectionHeader('Recent searches', trailing: 'Clear all' textMuted)`
  and plain `AppListRow`s (history icon, term, ×), no cards.
- Results: `PosterGrid` with badges (3 columns). Drop `_AnimatedGridItem`'s entrance
  animation if it costs frames; keep if cheap.
- No results: `EmptyState(search_off, 'No matches for "x"', body: 'Try another
  spelling or switch to All.')`.
- Note: the main checkout has uncommitted edits in `search_view.dart`; the builder
  must rebase onto whatever lands there.

## 5. View all (`view-more/views/view_more_view.dart`)

Today: red-to-dark page gradient, custom back row with bold 24 title.

- `PageAppBar(title)`; `FilterPill` row stays (already the Home pill); grid =
  `PosterGrid`. No gradient. Loading = `surface` poster placeholders in the grid shape.

## 6. Watch history (`watch_anime_history/views/watch_anime_history_view.dart`)

- `PageAppBar('Watch history', actions: clear (danger confirm))`.
- Rows instead of a poster grid: `AppListRow` with 112×63 thumb (poster cropped top)
  + 3 px red progress bar under the thumb where progress is known, title, "E4 ·
  2 days ago". Tap behaviour unchanged. Builder may keep the grid if the history model
  has no progress per item; then use `PosterGrid` with the Continue-watching card
  look from Home.
- Empty: `EmptyState(history, 'No history yet')`.

## 7. Downloads / offline (`downloads/views/downloads_view.dart`)

Today: its own `#0E0E12` background, header, search bar, chips, per-anime sections.

- Page `background` (drop `_bg`). `PageAppBar('Downloads')` with storage used as a
  `textMuted` caption under the title.
- Search field = the search-page field. Filter chips → `FilterPill`.
- Each anime = `SectionHeader(title, trailing: count)` + episode `AppListRow`s
  (leading thumb or `_LeadingIcon`, title "Episode n", status line `textMuted`;
  progress as a thin red bar under the row while downloading; failed in `danger`).
- Manga downloads section uses the same parts. Empty / no-results → `EmptyState`.

## 8. Manga tab (`manga_home`, `manga_detail`, `manga_reader`, `manga_history`, `manga_downloads`)

Manga detail and reader are already close to the target (dark banner, neutral
scrims); Manga home is mostly there but uses a red "Manga" wordmark, red app-bar
icons, and coloured bars (red/green) before section titles.

- **Manga home:** `PageAppBar` styled like the Home header (logo-less: "Manga" white
  Poppins 20/700; history + search icons white). Section titles = `SectionHeader` (no
  coloured bars). Rows use `PosterCard` sizing from Home (112×160) instead of the
  larger cards. "Continue reading" = Home continue-row look: poster, 3 px red progress
  bar, "Ch 12 · p 7/37" caption `textMuted` (today in red). Genre row → `FilterPill`s.
  Streak chip → `SurfaceCard`-style chip with gold flame (keep). Long-press menu →
  `AppSheet`.
- **Manga detail:** keep the banner; title Poppins 24/800; status pill and meta chips →
  `MetaLine` + one status `FilterPill(filled)`; read buttons → `PrimaryButton`
  "Read"/"Continue Ch n" + `SecondaryButton` "Readlist"; synopsis + "More"; chapter
  list rows = the watch-page episode row mapping (number column, read → `textMuted`
  + check, current → red left bar, download icon `textMuted`). Comments and readlist
  sheets → `AppSheet`. "You may also like" → poster row.
- **Reader chrome:** keep the black scrims; top bar title Poppins 15/700, chapter
  caption Mulish 12 `textMuted`; bottom slider played part red, thumb white; settings
  sheet → `AppSheet` with switch rows. No other change (reading UX is good).
- **Manga history / downloads:** `PageAppBar`, `AppListRow` with cover thumbs,
  `EmptyState`.

## 9. Settings (`settings/views/settings_view.dart`)

Today: animated gradient background, glass app bar, glass containers, red section
titles and icons.

- Plain `background`, `PageAppBar('Settings')`.
- Profile header stays first (same component as My List's profile card).
- Sections = caption-style headers (Mulish 13/700 `textMuted`, uppercase off, 24 top
  gap) + one `SurfaceCard` of `AppListRow`s per section. Icons `textMuted`; switches:
  active track white, thumb black (Material 3 `Switch` themed), inactive `border`.
- The "Go VIP" row keeps its gold accent (it is the VIP signifier, not a decoration).
- Player selector → `FilterPill` pair or a row opening an `AppSheet` with check rows.
- Sign out / delete data rows: `danger` text, no icon colour.

## 10. Comments (`lib/app/views/views/comments_sheet.dart`)

Already a sheet on `background` with radius 16.

- Move to `AppSheet` styling (`surfaceElevated`, handle, title "Comments · n").
- Comment row: avatar 36, name Mulish 14/700 + "· 2d" `textFaint`, body Mulish 14
  `text`, actions (like, reply) `textMuted` icons 18; liked = red (it's an action
  state), reply link `textMuted`. VIP name badge stays gold.
- Composer pinned at the bottom: `surface` field radius 20, send icon white (disabled
  `textFaint`). Spoiler / report menus → `AppSheet`. No behaviour change.

## 11. Bottom navigation bar (`home_screen/views/home_screen_view.dart`)

Seen on the phone: the last Home row *does* clear the bar at the end of the scroll, but
the bar is see-through while scrolling — row titles read clearly behind it on Home, and
on the Manga tab poster art shows through the clipped rounded corners.

- Opaque `background` (alpha 1.0), no rounded top corners (they leave transparent
  corners with `extendBody: true`), a 1 px `border` top line.
- Height 64 + safe inset; icons 24; selected = `text` white icon + label Mulish
  12/700 **with** a small red dot/bar under the icon (red as the "where you are"
  marker, label white); unselected = `textMuted` icon and label (show labels on all
  three — three items have room, and unlabeled icons were the first thing that looked
  "unfinished").
- Keep `extendBody` only if a page needs it; otherwise turn it off so Flutter pads the
  body itself. If kept, every tab body adds `kBottomNavHeight + safe inset` bottom
  padding (one shared constant).
- Nav rail (tablet) gets the same colours.

## 12. Login / onboarding

Out of scope except: if their buttons are plain `ElevatedButton`s, swap to
`PrimaryButton`/`SecondaryButton` when it's a one-line change. No layout work.

## Order of work

1. Shared components (`lib/widget/ui/`), Home switched to them (no visual change on
   Home), bottom nav.
2. Detail page.
3. Watch page (below the player only).
4. My List, search, View all.
5. Manga home, detail, reader chrome, history, downloads.
6. Settings, watch history, downloads, comments sheet.

Each step ships on its own; screens not yet done keep working with the old look.

## Approaches considered

- **A. Shared component kit + per-screen restyle (chosen).** Extract ~10 widgets from
  what Home already built, then restyle screen by screen, keeping every controller and
  route as is. Cost is moderate, each screen is a reviewable diff, and the result is
  consistent because every screen draws from the same parts.
- **B. Theme-only pass.** Retarget `ThemeData` and the NooN-era aliases (e.g. point
  `AppColors.hiAnime` at `text`) so ~120 call sites go neutral at once. Cheapest, but
  blunt: the alias also drives progress bars, selection and the now-playing marker
  that *should* stay red, it leaves the gradients/glass layers and inconsistent
  layouts in place, and it can't fix the detail-page title-over-art problem. Useful as
  a *last* step to catch stragglers, not as the plan.
- **C. Re-layout the flows** (e.g. episodes on the detail page, a combined
  detail+watch page like some streaming apps). Bigger win in places, but it changes
  behaviour and navigation, which the user didn't ask for and which this spec rules
  out as a non-goal.

## Problems seen on the phone that are bugs, not style

Recorded here so they aren't lost; fixing them is separate from this restyle unless the
builder touches the same lines.

1. **Detail hero title unreadable on bright art** (The Bad Guys: white title over white
   key art). Fixed by the new layout (title below the art).
2. **Detail page content bleeds through the status bar** while scrolling (rating stars
   visible behind the clock); the app bar paints from below the inset only.
3. **Bottom nav is see-through** on Home (titles readable behind it) and shows art
   through its rounded corners on Manga. Last Home row does clear it at the end.
4. **Episode titles repeat the show name** ("The Bad Guys: Breaking In 1…" on every
   row) so the distinguishing number is cut off.
5. **Current episode not scrolled into view**: playing E1 with "Newest" sort leaves it
   at the bottom of the list.
6. **Watch page loading shows a thin red vertical bar** in the player area (then the
   video appeared); before that, a blank black box with no spinner.
7. **Manga "Continue reading" says "Ch 0"** for both items (Solo Leveling p 7/37, Grand
   Duke p 21/134) — chapter number likely not parsed.
8. **Preview sheet meta shows the raw type "series"** in lower case.
9. **My List title is off-centre** in its glass app bar.

## Left to the builder

- Exact animation durations; whether the action-strip download ring animates.
- Whether `PosterGrid` wraps or replaces `SmallAnimeListGridView` internals.
- The My List language filter (include only if it is client-side and cheap).
- Widget test structure (golden tests for the shared kit are welcome, not required).
