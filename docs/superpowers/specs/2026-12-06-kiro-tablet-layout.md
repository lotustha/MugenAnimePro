# Kiro on tablets: two-pane layout — design

Date: 2026-12-06. Branch `feat/kiro-design`, worktree `D:\surajanime-home`.

## Intent

The owner looked at the app on a Xiaomi Pad 7 and asked: "redesign the tab layout for
all pages". On a tablet every page is the phone layout stretched: a thin rail, a huge
upscaled poster as the Home billboard, the video across the full width with the episode
list under it when held upright, sign-in squeezed into a strip at the top of an empty
page, settings rows and notices as wide as the screen. The owner chose **two-pane tablet layouts** over a
tidy-up of the single column and over designing it in Stitch (2026-12-06).

A tablet should feel like the app was drawn for it: content sized for reading at arm's
length, two things side by side where a phone shows them one after the other, nothing
stretched.

## Goals

1. Every page has a layout for a wide window that uses the width on purpose.
2. Pages that show a thing and a list about it (anime detail, watch page, manga detail)
   are two panes when there is room.
3. Forms, sheets, dialogs and settings are a centred column of a comfortable width.
4. Works upright and sideways, and reflows when the window is resized or rotated.

## Non-goals

- No change on phones. Every phone screen renders exactly as before this work.
- No new features, no new navigation, no new data. A pane shows what the page already
  shows.
- No fold or multi-window special cases beyond reflowing by window width.
- The fullscreen player is unchanged.

## Anti-goals

- A phone in landscape getting a tablet layout (the watch page is the only phone screen
  that rotates; it keeps its current landscape behaviour).
- Losing scroll position, playback, form text or sheet state when the tablet is rotated.
- Text lines longer than about 75 characters, or tap targets smaller than on the phone.

## Approaches considered

1. **Two-pane tablet layouts (chosen).** Shared size classes and three small layout
   widgets, then each page opts in. Biggest change, about 20 files.
2. **Tidy the single column.** Cap and centre what is stretched. Quick, but pages still
   read as a big phone.
3. **Owner designs tablet screens in Stitch.** Most faithful to the owner's taste, but
   nothing ships until an export exists.

## Size classes

One place decides, `lib/app/utils/responsive.dart` (it already has `WindowSize`,
`isTabletLayout` and `isWideDevice`):

| Class | Window width | Typical device | Layout |
|---|---|---|---|
| compact | < 600 dp | phones | today's phone layout, untouched |
| medium | 600–839 dp | tablet held upright (Pad 7: 776 dp) | rail, centred columns, denser grids, side-by-side where both halves stay comfortable |
| expanded | ≥ 840 dp | tablet sideways (Pad 7: 1164 dp), large tablets | everything in medium, plus the two-pane watch page and a labelled side bar |

`WindowSize` already has these three classes at 600 and 840 (pinned by
`test/responsive_test.dart`). What is missing is a tablet-only gate: `isTabletLayout`
is true for a phone turned sideways on the watch page (832 dp wide). Everything in this
design is gated on one new predicate, `layoutSize`, which is `windowSize` on a tablet
(`isWideDevice`, shortest side ≥ 600 dp) and `compact` on a phone however it is held.

Inside the shell the content pane is narrower than the window (by the rail), so a grid
takes its column count from the width it is given (`LayoutBuilder`), not from the
window. The tablet page gutter becomes 24 dp (`kPageGutterTablet`, today 20), and Home's
shelves, pills and comment shelf use that token instead of their own numbers.

## Shared pieces (`lib/widget/ui/adaptive.dart`, new)

- `CenteredColumn({maxWidth = 640, child})`: centres its child and caps its width. Used
  by forms, settings, lists of rows and reading text. Compact: passes the child through.
- `TwoPane({start, end, startWidth, gap = 24})`: two panes side by side, each scrolling
  on its own, with a hairline (`AppColors.border`) between. The caller decides when to
  use it; it does not choose a breakpoint itself.
- `adaptiveGridExtent(context, {compact, tablet})`: the max tile width for a grid, so
  grids gain columns instead of bigger tiles.
- Sheets and dialogs: on tablets one theme override in the app's builder caps every
  bottom sheet at 560 dp (Material's own default is 640) and every dialog at 480 dp, so
  the sheets and dialogs that do not go through `AppSheet` are covered too. Phones,
  including a phone turned sideways, keep today's widths.
- The surfaces that set their own width are capped by hand: the notice bar
  (`AppNotice`) and the in-app overlay at 560 dp centred, the promo modal
  (`MugenMessageModal`) and the rating prompt at 480 dp. The unlock prompt is already
  400 dp and stays.

## The shell

- Medium: the rail stays as it is (icon above label, 80 dp). Expanded: the same rail,
  extended (220 dp, label beside the icon, the mark and "Kiro" at the top).
- One logo: the mark sits at the top of the rail. The Home header on tablets drops its
  own mark and wordmark and keeps the VIP badge and the search button.
- The bottom of the rail holds the profile avatar. It pushes the Settings page, as the
  profile card on My List does today.

## Pages

**Home.** The billboard on tablets is a card, not an upscaled poster: text on the left
(language badge, title, type and genres, Play and My List, page dots), the poster on
the right at its own 2:3 shape and full sharpness, on `surface`. Height about 360 dp.
Auto-advance, swipe and order are unchanged. Shelves keep their order; a shelf poster is
132 × 188 dp so a row shows more titles instead of larger ones (the same size feeds
"More like this" and the manga rails). Shelf titles and "See all" align to the page
gutter.

**Grids** (search results, view all, watch history, My List, manga lists, wallpapers):
tiles keep roughly phone size and the grid gains columns: posters at most 150 dp wide
(on the Pad 7: 5 columns upright, 6 sideways inside the shell and 8 on a pushed page),
wallpapers at most 200 dp (4 upright, 5 sideways). The search field is capped at
640 dp. Manga lists already size by tile width and only take the new gutter.

**Anime detail** (medium and expanded): two panes. Start pane, 300 dp, stays in place:
poster (its height capped so the pane fits), language badge, title, facts line, Play
and My List; it scrolls on its own only if the window is too short. End pane scrolls:
the rating and comments group, synopsis, details, "More like this". The app bar spans
both.

**Watch page.** Already two panes whenever the window is wider than it is tall (player
and its sections on the left, the episode list on the right), and stacked upright. That
stays: upright, a split would shrink the video. The player widget is never moved in the
tree. One gap is closed: turning the tablet today throws away the episode list's
position (the two layouts use two scroll views); the first visible episode is carried
across, and if the list was out of view the playing episode is shown. The watch-party
room has the same split and is left alone.

**Manga detail** (medium and expanded): two panes under a plain app bar (the banner is
a phone device): cover, title, facts, Read, the Readlist / Comments / Share row and the
readlist extras on the start; genres, synopsis, the chapter list and "You may also
like" on the end.

**Manga reader.** The vertical strip is already capped (820 dp); it becomes 720 dp.
Paged mode, bars and gestures unchanged.

**News.** Medium: one column capped at 720 dp (as now), lead story first. Expanded: the
lead story and, under it, the rows in two columns across the pane. The article page
keeps its 720 dp reading column.

**Wallpapers.** More columns (see Grids). The preview is unchanged.

**My List.** The profile card is capped at 640 dp; the grid follows Grids; the empty
state stays centred.

**Settings, notifications, downloads, manga downloads and history, watch parties,
VIP, My List in list mode.** A centred column capped at 640 dp (720 for lists with
thumbnails). Group captions align with the column. The schedule and filter pages have
no way in from the app today and are not touched.

**Sign in, create account.** The form (already capped at 480 dp) is centred vertically
as well as horizontally, inside a `surface` card with a hairline border and radius 16,
40 dp padding (560 dp outside). "New here? Create an account" moves inside the card, under the action. With
the keyboard open the card scrolls so the focused field and the action stay visible.

**Onboarding.** Medium: art, headline, body, dots and button stacked and centred in
the existing 560 dp column, art about 320 dp tall. Expanded: art on the left half, text and button
on the right half, vertically centred. Skip stays top right.

**Splash.** Unchanged (already centred).

## Constraints

- Phones are pixel-identical: every existing widget test for compact widths keeps
  passing unchanged, and new tests pump each changed page at 390×844 as well as
  776×1242 (medium) and 1164×776 (expanded).
- Kiro tokens only (`AppColors`, `ui_tokens.dart`); no blur, no shadow, no gradient
  text. Motion as in the design system.
- State survives rotation: a page switches layout by rebuilding around the same
  controllers and scroll controllers, never by replacing the route.
- GetX module layout; no new packages; never edit `lib/generated/locales.g.dart`.
- One Flutter/Dart/Gradle command at a time on the build machine.

## My calls (the owner picked the direction; these details are mine)

- Upright tablets keep the watch page stacked; sideways it is already split. The idea
  of two columns of episode rows upright was dropped: the list's scroll maths assume one
  row per episode and the page has no test harness; not worth the risk for the gain.
- Tile sizes: posters at most 150 dp, wallpapers at most 200 dp, shelf posters 132 dp.
  Slightly smaller tiles than today's tablet (156–167 dp), more titles per screen.
- Tablet gutter 24 dp (was 20).
- The tablet billboard shows the poster sharp beside the text instead of stretching it,
  because the catalogue only has portrait posters.
- Reader strip capped at 720 dp; reading columns at 640–720 dp.
- Manga detail drops its banner on tablets for a plain app bar.
- The profile avatar at the bottom of the rail opens Settings.
- The sign-in footer link moves inside the card on tablets.

## Left to the builder

- Exact widget composition per page and which existing tablet branches are reused.
- Pane widths within ±40 dp where a page's content needs it.
- Test design, within: size classes pinned; each changed page tested at the three sizes
  for structure (what is beside what), for no overflow, and for the phone layout being
  untouched; rotation keeps state on the watch page and a form.
