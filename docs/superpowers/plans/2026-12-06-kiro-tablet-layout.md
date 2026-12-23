# Kiro Tablet Layout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give every page a layout made for a tablet (two panes where a page shows a thing and a list about it, centred columns for forms and rows, denser grids) while phones render exactly as before.

**Architecture:** One tablet-only predicate (`layoutSize`) and three small layout pieces in `lib/widget/ui/adaptive.dart` are built first (Task 1). Each page then opts in by branching on `layoutSize` around the widgets and controllers it already has; no route, controller or data changes. Tasks 2–6 own disjoint files and depend only on Task 1.

**Tech Stack:** Flutter, GetX, existing `lib/app/utils/responsive.dart`, `lib/widget/ui/*` kit, flutter_test widget tests.

**Spec:** `docs/superpowers/specs/2026-12-06-kiro-tablet-layout.md`

## Global Constraints

- Phones are pixel-identical. `layoutSize` is `compact` on every phone, including a phone turned sideways on the watch page (832×384 dp). No existing compact-width test changes its expectations.
- Size classes: compact < 600 dp, medium 600–839, expanded ≥ 840 (already in `WindowSize`). Tablet device = `isWideDevice` (shortest side ≥ 600).
- Test sizes: phone 390×844, medium 776×1242, expanded 1164×776. Idiom: `tester.view.physicalSize = size; tester.view.devicePixelRatio = 1; addTearDown(tester.view.reset);` then pump `GetMaterialApp(theme: darkTheme, home: …)`.
- Kiro tokens only (`AppColors`, `ui_tokens.dart`). No blur, shadow or gradient text.
- State survives rotation: layouts rebuild around the same controllers and scroll controllers; a keyed platform view (the player) is never moved in the tree.
- Grids inside the shell count columns from the width they are given (`LayoutBuilder`), not the window.
- No new packages. Never edit `lib/generated/locales.g.dart`. Never import `lib_refrence/`.
- One Flutter/Dart/Gradle command at a time: run through `fl.sh` (see CLAUDE.md), `flutter test --no-pub --concurrency=1 <files>`.
- `flutter analyze` stays at or below 67 notices.

## Review Focus

1. A phone turned sideways (watch page, 832×384): must get no tablet behaviour anywhere — gutters, sheets, dialogs, grids, notices stay as today.
2. Rotation in the middle of use: text typed in sign-in survives; an open sheet stays open and re-centres; a scrolled detail page does not jump to the top; the watch page keeps playing and keeps the episode in view.
3. A short window (1164×776 with the keyboard open, or split-screen 700×420): start panes and the sign-in card scroll instead of overflowing.
4. Large text (scale 1.3 and 2.0): extended rail labels, start-pane buttons, the billboard card and two-column news rows neither clip nor overflow.
5. Width given vs window width: a grid inside the shell (pane = window − rail) has the columns the pane fits; resizing across 600 or 840 keeps tab, scroll and form state.

## Code map (verified against the branch, 2026-12-06)

Line numbers were taken before the smoothness commits `f18b890..c446980`, which changed `poster_card.dart` (now also `posterGridView`, `posterImage`), `search_view.dart`, `view_more_view.dart`, `chapter_list.dart` (lazy rows), `manga_detail_view.dart`, `manga_home_view.dart`, `manga_widgets.dart`, `home_billboard.dart` (art warm-up) and the storage layer. Read the current file before relying on a line number.

- `lib/app/utils/responsive.dart`: `enum WindowSize { compact, medium, expanded }` (:6); `windowSize` (≥840, ≥600); `isTabletLayout` (:27) = window not compact (true for a phone sideways); `isWideDevice` (:40); `ContentWidthLimit` (:153); `pagePadding` 12/20/28 (:49).
- `lib/widget/ui/ui_tokens.dart`: `kPageGutter = 16`, `kPageGutterTablet = 20`, `pageGutter(c)` (:19).
- Shell `lib/app/modules/home_screen/views/home_screen_view.dart`: branch on `isWideDevice` (:118); `_buildNavRail` (:147-162); `_rail` (:166-198) `NavigationRail(labelType: all, leading: KiroMark(width: 32))`, default width 80. SDK: `extended: true` requires `labelType` none/null; `trailing` + `trailingAtBottom`; `minExtendedWidth`. Settings opens by `Get.to(() => SettingsView(), binding: SettingsBinding())` (`profile_summary_card.dart:46`). Pinned by `test/home_shell_test.dart:1016-1140`.
- Home: `hi_anime_home_view.dart` one `CustomScrollView`, slivers via `_box`/`ContentWidthLimit` (:56). Header `home_header.dart`: mark (:47), "Kiro" (:51-61), `VipBadge` (:63), search (:67); `HomeFilterPills` is a sliver (class :125, padding 16 at :135). Billboard `home_billboard.dart`: `_kMaxCardWidth = 640` (:32), `billboardCardHeight` (:41), `_Slide` (:300), `_Artwork` (:397), `_Dots` (:458); model has only `imageUrl` (portrait). Shelves use `posterSize(context)` (`poster_card.dart:20`: 112×160 / 140×200 / 160×228), gutters hard-coded `isTabletLayout ? 20 : 16` in `home_row.dart:37`, `home_top10_row.dart:36`, `home_continue_row.dart:43`, `home_party_shelf.dart:98`; comments shelf uses `pagePadding` (`community_comments_shelf.dart:137`).
- Grids: `PosterGrid` (`poster_card.dart:141`) with `_gridDelegate` (:124) from `posterGridColumns` (3/4/6 by window); callers `search_view.dart`, `lib/widget/small_anime_list_grid_view.dart` (view-more, watch history, show-all). My List grid: `ReorderableGridView.builder` with its own maths (`SmallAnimeListGrid/views/small_anime_list_grid_view.dart:133-183`), list mode rows (:186). Poster tile `mainAxisExtent = tile/0.70 + 28`: keep a fixed-count delegate. Manga `mangaGridDelegate` (`manga_shared/manga_widgets.dart:428`, max extent 170/140) is already pane-aware. Wallpapers `SliverMasonryGrid.count` (`wallpapers_view.dart:277`), skeleton (`wallpaper_tile.dart:107`), `wallpaperGridColumns` (`lib/app/data/content/wallpaper_rules.dart:22`, 2 / 3 from 600 / 4 from 900, pinned by `test/content/wallpaper_rules_test.dart`).
- Anime detail: `anime_detail_view.dart` one `CustomScrollView` + `PageAppBar(transparentUntilScroll:)` (:108-154); `_kTabletWidth = 720` (:29,:48) → `AnimeDetailHero(tablet:)` (`anime_detail_hero.dart:128-140`, art 40% width, pinned by `test/anime_detail_hero_test.dart:184`); `information()` (:217) holds rating + comments in one `AppListGroup`; `_detailCards` + skeleton (:268); `PosterRow` (:95).
- Watch page: `_PhoneBody` (`watch_anime_view.dart:209-279`) already splits when `maxWidth > maxHeight && !fullscreen`; `WatchPlayer` is child 0 of one `Flex`, keyed `controller.playerKey`; child 1 swaps `_EpisodePane` (`episodePaneScrollController`) and `_WatchScrollBody` (`scrollController`); `_revealed` (:481) resets on swap. Scroll maths: `listScrollTarget`/`paneScrollTarget` (`lib/app/utils/scroll_safety.dart:40,72`), `kEpisodeRowHeight = 68`. No widget test pumps the page.
- Manga detail: one `CustomScrollView`, pinned `SliverAppBar(expandedHeight: 250)` banner (`manga_detail_view.dart:112-115`); actions row (:242-274), `ReadlistExtras` (:277), genres (:288), `_AlsoLikeRail` (:326), `_ReadButtons` tablet branch (:368); `MangaChapterSection` (`chapter_list.dart:76`). Reader: `_kStripMaxWidth = 820` (`manga_reader_view.dart:19`).
- News: `kNewsColumnMaxWidth = 720` via `NewsColumn` (`news_cards.dart:25-41`); `news_view.dart:195-218` hero + `SliverList.builder`.
- Stretch today: Settings (`settings_view.dart:96-103`), Downloads (`downloads_view.dart:70`), manga downloads (:91), manga history (:54), watch-party list (`watch_party_list_view.dart:55-105`), VIP (`vip_page_view.dart:26`), notifications (`notification_view.dart:14`), `ProfileSummaryCard` (`profile_summary_card.dart:43`), search field (`search_view.dart:78`).
- Auth: `AuthFormPage` (`login/views/auth_form_parts.dart:24`), `_maxWidth = 480` (:37), `Column(spaceBetween)` (:63-86) with `AuthFooter` at the foot. Onboarding: `_kMaxContentWidth = 560` (`onboarding_view.dart:25`), dots and button outside the `PageView` (:94-115).
- Sheets/dialogs: Material 3 already caps sheets at 640; `AppSheet.show` (`app_sheet.dart:30`) plus 11 raw sheets; ~14 raw `AlertDialog`s; `AppNotice` is an overlay `Positioned(left: 12, right: 12)` (`app_notice.dart:126`); `RewardedOptInDialog` capped 400; `MugenMessageModal` (`lib/widget/mugen_message_modal.dart:38`, image `height: 160, fit: cover`); `InAppOverlay` (`lib/widget/in_app_overlay.dart:66`); rating `showFancyReviewDialog` (`HiAnimeHome/controllers/animatedRatingDialogue.dart:33`). `GetMaterialApp(builder: guardZeroWindow)` (`lib/main.dart:271`).

---

### Task 1: Foundation (tablet predicate, layout pieces, sheets, dialogs, grid columns)

**Files:**
- Modify: `lib/app/utils/responsive.dart`, `lib/widget/ui/ui_tokens.dart`, `lib/widget/ui/poster_card.dart`, `lib/widget/small_anime_list_grid_view.dart`, `lib/main.dart` (builder only), `lib/app/views/views/app_notice.dart`, `lib/widget/mugen_message_modal.dart`, `lib/widget/in_app_overlay.dart`, `lib/app/modules/HiAnimeHome/controllers/animatedRatingDialogue.dart`
- Create: `lib/widget/ui/adaptive.dart`, `test/adaptive_test.dart`
- Test: `test/responsive_test.dart`, `test/ui_kit_page_test.dart`, `test/app_notice_test.dart`, `test/message_surfaces_test.dart`, tests that pin `kPageGutterTablet` or poster sizes at tablet widths

**Interfaces — Produces:**
```dart
// responsive.dart, on BuildContext
WindowSize get layoutSize;   // isWideDevice ? windowSize : WindowSize.compact
bool get isTabletUi;         // layoutSize != WindowSize.compact

// ui_tokens.dart
const double kPageGutterTablet = 24;      // was 20
// pageGutter(c): 24 when c.isTabletUi; 20 for a phone whose window is ≥ 600 wide (as today); else 16

// adaptive.dart
const double kColumnMaxWidth = 640;
const double kListColumnMaxWidth = 720;
const double kTabletSheetMaxWidth = 560;
const double kTabletDialogMaxWidth = 480;
class CenteredColumn extends StatelessWidget {
  const CenteredColumn({super.key, this.maxWidth = kColumnMaxWidth, required this.child});
}   // compact: returns child unchanged; else Align(topCenter) + ConstrainedBox(maxWidth)
class TwoPane extends StatelessWidget {
  const TwoPane({super.key, required this.start, required this.end,
      required this.startWidth, this.gap = 24});
}   // Row[SizedBox(startWidth, start), hairline AppColors.border 1 dp, gap, Expanded(end)], crossAxis stretch
int columnsForWidth(double width, {required double maxTile, required double gap, required int min});
    // smallest count ≥ min whose tile ((width - gap*(n-1))/n) is ≤ maxTile
Widget tabletSurfaces(BuildContext context, Widget? child);
    // on isWideDevice: Theme override with bottomSheetTheme.constraints maxWidth 560 and
    // dialogTheme constraints maxWidth 480; otherwise child unchanged. Composed in main.dart's builder
    // around guardZeroWindow.

// poster_card.dart
const double kTabletPosterMaxTile = 150;
Size posterSize(BuildContext c);   // isTabletUi: Size(132, 188); phones unchanged
// PosterGrid: columns from LayoutBuilder width on tablets (columnsForWidth, maxTile 150, min 4); phones keep 3
```

- [ ] **Step 1: Failing tests.** `test/responsive_test.dart`: `layoutSize` is compact at 390×844 and at 832×384, medium at 776×1242, expanded at 1164×776; `pageGutter` 16 / 20 (832×384) / 24. `test/adaptive_test.dart`: `CenteredColumn` passes the child's full width at 390 and caps at 640 centred at 776; `TwoPane` gives `start` exactly `startWidth` and `end` the rest, with one 1-dp `AppColors.border` line; `columnsForWidth(688, maxTile: 150, gap: 8, min: 4) == 5`, `(944, …) == 6`, `(1116, …) == 8`, `(300, …) == 4`; a `showModalBottomSheet` under `tabletSurfaces` is ≤ 560 wide at 1164×776 and full width at 390×844 and at 832×384; an `AlertDialog` is ≤ 480 wide on the tablet. `AppNotice` at 1164×776 is ≤ 560 wide and centred; at 390 it is 12 dp from each edge. `PosterGrid` in a 688-wide box at 776×1242 has 5 columns; at 390×844 it has 3. `posterSize` is 132×188 at 776×1242 and unchanged at 390×844.
- [ ] **Step 2: Run them, see them fail** (`fl.sh flutter test --no-pub --concurrency=1 test/adaptive_test.dart test/responsive_test.dart test/app_notice_test.dart`).
- [ ] **Step 3: Implement** the interfaces above. `MugenMessageModal` and the rating dialog: `ConstrainedBox(maxWidth: 480)` on tablets; the promo image keeps `height: 160, fit: cover` on phones and on tablets is shown with `BoxFit.contain` inside a 16:9 box so a tall store graphic is not cropped. `InAppOverlay`: 560 centred on tablets.
- [ ] **Step 4: Update tests that pinned 20** as the tablet gutter or 140×200 / 160×228 as tablet poster sizes; phone expectations stay untouched.
- [ ] **Step 5: Run the touched test files; all pass.**
- [ ] **Step 6: Commit** `feat(tablet): tablet-only size class, layout pieces, capped sheets and dialogs`.

### Task 2: Shell and Home

**Files:** `lib/app/modules/home_screen/views/home_screen_view.dart`; `lib/app/modules/HiAnimeHome/views/{hi_anime_home_view,home_header,home_billboard,home_row,home_top10_row,home_continue_row,home_party_shelf,home_downloads_card}.dart`; `lib/app/views/views/community_comments_shelf.dart`. Tests: `test/home_shell_test.dart`, `test/home_billboard_test.dart`, `test/home_rows_test.dart`, `test/home_continue_row_test.dart`, `test/home_unified_view_test.dart`.

**Interfaces — Consumes:** `layoutSize`, `isTabletUi`, `pageGutter`, `posterSize` (Task 1).

- [ ] **Step 1: Failing tests.** Shell at 776×1242: a rail 80 wide with labels under icons, `KiroMark` at the top, and at the bottom an avatar button with semantics label `Settings` whose tap pushes `SettingsView`. At 1164×776: the rail is extended, ≥ 220 wide, labels beside icons, "Kiro" beside the mark. Selected tab and each tab's state are kept when the size changes between the two. Home header on tablets has no `KiroMark` and no "Kiro" text, keeps `VipBadge` and search; on 390×844 it has both, as today. Billboard at 776×1242 and 1164×776: one card ≤ 360 tall in which the poster keeps a 2:3 box at the trailing side and is not wider than its box, and title, facts line, Play, My List and the dots are at the leading side; at 390×844 the existing billboard tests pass unchanged. Shelves on tablets start at `pageGutter` (24) and their posters are 132 wide; pills start at 24.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement.** Rail: `extended: context.layoutSize == WindowSize.expanded`, `labelType` none when extended, `minExtendedWidth: 220`, `trailing` avatar with `trailingAtBottom: true` (photo from the signed-in user, initial otherwise, the same source `ProfileSummaryCard` uses). Billboard: on `isTabletUi` `_Slide` lays out `Row[Expanded(text column), poster box (height − 32) × 2/3]` on `AppColors.surface`, radius `kCardRadius`; timer, page controller, order and dots logic untouched; the art's decode width follows the poster box. Replace the hard-coded `isTabletLayout ? 20 : 16` and the pills' 16 with `pageGutter(context)`.
- [ ] **Step 4: Run** the five test files; pass. **Step 5: Commit** `feat(tablet): side bar with profile, one logo, and a Home billboard card`.

### Task 3: Detail pages (anime, manga)

**Files:** `lib/app/modules/AnimeDetail/views/{anime_detail_view,anime_detail_hero,anime_detail_skeleton}.dart`; `lib/app/modules/manga_detail/views/{manga_detail_view,chapter_list}.dart`. Tests: `test/anime_detail_hero_test.dart`, `test/manga/manga_detail_test.dart`, new `test/anime_detail_tablet_test.dart`.

**Interfaces — Consumes:** `TwoPane`, `isTabletUi`, `pageGutter`.

- [ ] **Step 1: Failing tests.** Anime detail at 776×1242 and 1164×776: a `TwoPane` with a 300-wide start holding poster, badge, title, facts, Play, My List; the end holds rating+comments, synopsis, details, "More like this"; scrolling the end leaves the start's Play at the same position; at 1164×600 the start pane scrolls and nothing overflows; the app bar spans both. At 390×844 the existing tests pass unchanged. Manga detail on tablets: no `SliverAppBar` banner, a plain `PageAppBar`, start pane with cover, title, facts, Read buttons, Readlist / Comments / Share and readlist extras; end pane with genres, synopsis, `MangaChapterSection`, "You may also like"; the chapter filter, range picker and read marks work as in the phone tests.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement** by branching the page body: phone → today's single `CustomScrollView`; tablet → `TwoPane(start: SingleChildScrollView(start column), end: CustomScrollView(same slivers minus the hero) on the page's existing scroll controller)`. The poster in the start pane is height-capped to `min(450, available − rest)`. The 40%-art hero rule stays for phones wider than 720 only if still reachable; otherwise delete it with its test and say so.
- [ ] **Step 4: Run; pass. Step 5: Commit** `feat(tablet): two-pane anime and manga detail`.

### Task 4: Watch page keeps the episode in view across rotation

**Files:** `lib/app/modules/watch-anime/views/watch_anime_view.dart`, `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart`, `lib/app/utils/scroll_safety.dart`. Tests: `test/scroll_safety_test.dart`, `test/pane_scroll_target_test.dart`, new `test/watch_rotation_handoff_test.dart`.

**Interfaces — Produces:** `int? firstVisibleEpisodeIndex({required double offset, required double leadingExtent, required double rowHeight, required int count})` in `scroll_safety.dart` (null when the list has not been reached: `offset < leadingExtent`); the controller records it from whichever scroll controller is attached when the layout swaps, and the layout that mounts next jumps to that row (or to the playing row when it is null).

- [ ] **Step 1: Failing unit tests** for `firstVisibleEpisodeIndex` (before the list → null; exact row boundaries; clamped at `count − 1`) and for the hand-off function choosing remembered row vs playing row.
- [ ] **Step 2: See them fail. Step 3: Implement**; the `Flex` and the keyed `WatchPlayer` are not restructured. **Step 4: Run; pass. Step 5: Commit** `fix(watch): turning the device keeps the episode list where it was`.

### Task 5: Grids, My List, wallpapers, manga lists and reader

**Files:** `lib/app/modules/search/views/search_view.dart`, `lib/app/modules/view-more/views/view_more_view.dart`, `lib/app/modules/watch_anime_history/views/watch_anime_history_view.dart`, `lib/app/modules/SmallAnimeListGrid/views/small_anime_list_grid_view.dart`, `lib/app/views/views/profile_summary_card.dart`, `lib/app/modules/wallpapers/views/{wallpapers_view,wallpaper_tile}.dart`, `lib/app/data/content/wallpaper_rules.dart`, `lib/app/modules/manga_shared/manga_widgets.dart`, `lib/app/modules/manga_home/views/*`, `lib/app/modules/manga_history/views/*`, `lib/app/modules/manga_downloads/views/*`, `lib/app/modules/manga_reader/views/manga_reader_view.dart`. Tests: `test/my_list_view_test.dart`, `test/search_restyle_test.dart`, `test/content/wallpapers_view_test.dart`, `test/content/wallpaper_rules_test.dart`, `test/manga/*`.

**Interfaces — Consumes:** `columnsForWidth`, `CenteredColumn`, `kTabletPosterMaxTile`, `isTabletUi`, `pageGutter`. **Produces:** `int wallpaperColumnsForWidth(double width, {required bool tablet})` (phones: today's rule; tablets: `columnsForWidth(width, maxTile: 200, gap: grid gap, min: 3)`).

- [ ] **Step 1: Failing tests.** My List grid in a 688-wide pane: 5 columns; reordering still works; list mode rows and `ProfileSummaryCard` are ≤ 640 wide and centred on tablets. Search field ≤ 640 wide on tablets, full width on phones. Wallpapers: 4 columns in a 688 pane, 5 in 944, 2 at 390; skeleton matches. Manga lists use the 24 gutter on tablets. Manga history and downloads rows ≤ 720 centred. Reader strip: page width ≤ 720 at 1164×776.
- [ ] **Step 1b: Two leftovers from the smoothness work, same files, test-first.** (a) Search's pull-to-refresh and load-more have never fired (the grid sits inside the refresher's scroll view and takes all the height): make the results grid the `SmartRefresher`'s own scrollable (`posterGridView`, as View all does), so a second page of results loads at the end of the list and pull-to-refresh works; test with a fake controller that `onLoading` is called on reaching the end and `onRefresh` on a pull, on phone and tablet sizes; keep the chip-change return to the first row. This is a bug fix and applies to phones too. (b) `MangaCover` shows its art through the image package's default 1000 ms placeholder fade: set `fadeOutDuration` to 160 ms (the design system's motion range); test the duration on the widget.
- [ ] **Step 2: See them fail. Step 3: Implement** (My List's own delegate takes its count from `LayoutBuilder` + `columnsForWidth`). **Step 4: Run; pass. Step 5: Commit** `feat(tablet): denser grids, capped lists and a narrower reader strip`.

### Task 6: Columns and forms (settings, lists of rows, news, sign in, onboarding)

**Files:** `lib/app/modules/settings/views/settings_view.dart`, `lib/app/modules/notification/views/notification_view.dart`, `lib/app/modules/downloads/views/downloads_view.dart`, `lib/app/modules/watch-party/views/watch_party_list_view.dart`, `lib/app/modules/vip_page/views/vip_page_view.dart`, `lib/app/modules/news/views/{news_cards,news_view,news_detail_view,article_body}.dart`, `lib/app/modules/login/views/{auth_form_parts,login_view,create_account_view}.dart`, `lib/app/modules/onboarding/views/onboarding_view.dart`. Tests: `test/settings_restyle_test.dart`, `test/downloads_restyle_test.dart`, `test/content/news_view_test.dart`, `test/content/news_detail_test.dart`, `test/login_view_test.dart`, `test/create_account_view_test.dart`, `test/onboarding_view_test.dart`.

**Interfaces — Consumes:** `CenteredColumn`, `kColumnMaxWidth`, `kListColumnMaxWidth`, `layoutSize`, `isTabletUi`, `pageGutter`.

- [ ] **Step 1: Failing tests.** Settings, notifications, VIP at 776×1242: content ≤ 640 wide, centred; downloads and watch parties ≤ 720. News at 1164×776 (pane 944): the lead story on top and rows in two columns, every row reachable, load-more still fires at the end; at 776×1242 one 720 column; at 390 unchanged. Sign in and create account on tablets: the form sits in a card (fill `AppColors.surface`, 1-dp `AppColors.border`, radius 16) whose centre is within 40 dp of the screen's vertical centre, the footer link is inside the card, text typed survives a size change 776×1242 → 1164×776, and with a 300-dp keyboard inset at 1164×776 the action button can be scrolled into view with no overflow; at 390×844 every existing test passes unchanged. Onboarding at 776×1242: art, headline, body, dots and button centred in the 560 column; at 1164×776: art in the left half, text, dots and button in the right half, vertically centred; the three slides, Skip, Next, Get started and the double-tap guard behave as in the phone tests at all three sizes.
- [ ] **Step 2: See them fail. Step 3: Implement.** News two columns: a `SliverGrid` with `SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: row height measured for the current text scale)`, or two `SliverList`s side by side in a `SliverCrossAxisGroup`; whichever keeps the load-more trigger. Onboarding expanded: the `PageView` holds only the art; headline and body switch with the page index beside it.
- [ ] **Step 4: Run; pass. Step 5: Commit** `feat(tablet): centred columns, sign-in card and a side-by-side onboarding`.

### Task 7: Whole suite, release build, tablet look

- [ ] Full suite in two halves and `flutter analyze` (≤ 67). Update CLAUDE.md: `layoutSize` vs `isTabletLayout`, `adaptive.dart`, the tablet gutter.
- [ ] `flutter build apk --release --target-platform android-arm64` (no `--no-pub`), install on the tablet when the owner says it is free, and look at every page upright and sideways.
