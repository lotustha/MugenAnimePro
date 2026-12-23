# Restyle the rest of the app — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every screen outside Home (detail, My List, search, View all, Manga, settings, history, downloads, comments, bottom nav, the watch page around the player) uses the Home palette, type and one shared kit of parts, with no behaviour change.

**Architecture:** First a small kit under `lib/widget/ui/`, promoted from the Home widgets (`HomeRowHeader`, `HomePlayButton`/`HomeMyListButton`, `HomePosterCard`, `spotlightMeta`), and Home switched to it with no visual change. Then one task per screen restyles only the drawing: every controller, route, tap target and visibility rule stays as it is. Where a screen's logic is tangled into its widgets, the task pulls out a pure function or a plain-input widget so it can be widget-tested without the real controller.

**Tech Stack:** Flutter 3.47, GetX, `cached_network_image`, `reorderable_grid_view`, `pull_to_refresh` (all existing). No new packages.

**Spec (binding):** `docs/superpowers/specs/2026-12-03-app-restyle-design.md`

## Global Constraints

- Worktree `D:\surajanime-home`, branch `feat/unified-home`. Never touch `D:\surajanime`.
- **Restyle only.** No data or behaviour change, no new endpoints, no new data fields, no new dependencies. Where a screen shows a thing today it still shows it; where it hides it, it still hides it. Ads/VIP/unlock rules, download logic, rating/comment and party behaviour stay as they are.
- **Player overlay excluded.** Never edit `lib/app/modules/watch-anime/views/watch_player.dart` or anything under `lib/app/modules/watch-anime/playback/`: the modern-player plan (`2026-12-03-modern-player-ui.md`) owns them and is being built in this same worktree at the same time. Keep `kWatchAccent`/`kWatchDark`/`kWatchSurface` (defined in `watch_player.dart`) as they are; restyled code uses `AppColors` directly.
- Shared worktree: stage only the files your task lists (`git add <paths>`), never `git add -A` / `git add .` (the player plan's untracked files, such as `test/support/`, are not yours). If `git` reports `index.lock`, wait a few seconds and retry.
- `flutter analyze` must not exceed **119** issues. Full suite green before every commit: `flutter test --concurrency=1`. The machine has 8 GB: never run two Flutter/Gradle commands at once.
- Before every commit: `git checkout -- linux macos windows`. Never edit `lib/generated/locales.g.dart`; never import from `lib_refrence/`.
- Every commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- TDD: each task writes its failing widget/unit tests first. Widget tests check structure (which shared widget is used, resolved colours, sizes, text). No golden tests.
- `search_view.dart` and `settings_view.dart` have **uncommitted user edits in the main checkout** `D:\surajanime`. The search and settings tasks restyle this branch's current code and keep its current behaviour; those user edits get reconciled at merge time, not in this plan.
- **Palette (spec table):** page `AppColors.background`; cards/pills at rest `surface`; sheets/dialogs/menus `surfaceElevated`; separators `border`; headings/app-bar icons `text`; secondary text, row icons, chevrons `textMuted`; disabled/hints/locked padlock `textFaint`; primary action white fill + black text; secondary action white 20% fill + white text; accent `brand` **only** for progress, now-playing/reading marker, selected nav item, Hindi badge, liked state; VIP/ratings `gold`; watch party `partyAccent` (icon only); filler `warning` (text/outline only); destructive `danger` text.
- **Type:** Poppins (`kDisplayFont`) page title 20/700, section header 17/700, detail title 26/800; Mulish body 14/500, row title 15/600, row subtitle 13/500 `textMuted`, pill 14/700, button 15/700, caption 12/600.
- **Spacing:** page gutter 16 (20 on tablet), section gap 24, card padding 16, card radius 12, poster radius 6, pill radius 17, button radius 8, sheet top radius 16.
- No `BackdropFilter`, no animated or full-page gradients, lists stay builders, images decoded at slot size.

## Review Focus

1. A restyle that quietly changes behaviour: a row tap that now does something else, a hidden row that now shows, an unlock path that moves. Tests pin the taps on every rewritten row/button (Tasks 3, 4, 5, 8, 10).
2. Long titles and large text scale (1.3×): app-bar titles, buttons, meta lines and episode rows must ellipsize, not overflow. Tests in Tasks 1, 2, 10.
3. Missing data: empty image URL, empty meta parts, no genres, no episodes. Parts render a `surface` box or nothing, never throw. Tests in Tasks 1, 2, 3.
4. Content under the status bar or the bottom nav: the detail app bar paints the status-bar strip once scrolled; tab bodies clear the opaque nav. Tests in Tasks 2, 4, 9.
5. Episode titles: the show-name prefix is stripped only when it really is the show name ("The Bad Guys: Breaking In 1" → "Episode 1"), never from a title that just starts with a common word. Tests in Task 10.

---

### Task 1: Shared kit, part 1 — tokens, section header, buttons, card, rows, empty state, meta line, pill variants; Home switched

**Files:**
- Create: `lib/widget/ui/ui_tokens.dart`, `lib/widget/ui/section_header.dart`, `lib/widget/ui/app_buttons.dart`, `lib/widget/ui/surface_card.dart`, `lib/widget/ui/app_list_row.dart`, `lib/widget/ui/empty_state.dart`, `lib/widget/ui/meta_line.dart`
- Modify: `lib/widget/filter_pill.dart` (add `filled`, `leading`, nullable `onTap`)
- Modify: `lib/app/modules/HiAnimeHome/views/home_row.dart` (delete `HomeRowHeader`, use `SectionHeader`), `home_continue_row.dart`, `home_downloads_card.dart`, `home_party_shelf.dart`, `home_top10_row.dart`, `lib/app/views/views/community_comments_shelf.dart` (all `HomeRowHeader` → `SectionHeader`)
- Modify: `lib/app/modules/HiAnimeHome/views/home_billboard.dart` (`HomePlayButton` / `HomeMyListButton` become thin wrappers; `spotlightMeta` capitalises the type)
- Test: `test/ui_kit_test.dart`; `test/home_billboard_test.dart` (one new `spotlightMeta` case)

**Interfaces — Produces:**
- `ui_tokens.dart`: `const kPageGutter = 16.0`, `const kPageGutterTablet = 20.0`, `double pageGutter(BuildContext c)` (tablet layout → 20); `const kSectionGap = 24.0`; `const kBottomNavHeight = 64.0`; `double bottomNavClearance(BuildContext c)` → `0` when `c.isWideDevice`, else `kBottomNavHeight + MediaQuery.paddingOf(c).bottom`. Text styles: `kPageTitleStyle` (Poppins 20/700 `text`), `kSectionTitleStyle` (Poppins 17/700 `text`), `kRowTitleStyle` (Mulish 15/600 `text`), `kRowSubtitleStyle` (Mulish 13/500 `textMuted`), `kBodyStyle` (Mulish 14/500 `text`), `kCaptionStyle` (Mulish 12/600 `textMuted`), `kGroupCaptionStyle` (Mulish 13/700 `textMuted`).
- `SectionHeader({required String title, VoidCallback? onSeeAll, Widget? trailing})` — exactly today's `HomeRowHeader` (48 tall, Poppins 17/700, `See all` TextButton Mulish 13/600 `textMuted`, min 44×44), plus `trailing` after `See all`.
- `PrimaryButton({required String label, required VoidCallback? onPressed, IconData? icon, double iconSize = 22, bool expand = true, bool compact = false, bool loading = false})` — `FilledButton(.icon)`, bg white, fg black, height 44 (compact 36), radius 8, text Mulish 15/700 (compact 13/700), label one line ellipsis; `expand` → `Size.fromHeight`, else min width 0; `onPressed == null` → bg `Colors.white.withValues(alpha: 0.38)`, fg `Colors.black54`; `loading` → a 20 px black `CircularProgressIndicator(strokeWidth: 2)` in place of the icon and the button disabled.
- `SecondaryButton` — same parameters minus `loading`; bg `Colors.white.withValues(alpha: 0.2)`, fg white.
- `HomePlayButton({required onPressed, label = 'Play'})` → `PrimaryButton(icon: Icons.play_arrow_rounded, iconSize: 26, ...)`; `HomeMyListButton(item)` keeps its `Obx` and toggle, drawing `SecondaryButton(icon: saved ? Icons.check_rounded : Icons.add_rounded, label: saved ? 'In My List' : 'My List')`. Home looks identical.
- `SurfaceCard({required Widget child, VoidCallback? onTap, EdgeInsetsGeometry padding = const EdgeInsets.all(16)})` — `surface`, radius 12, no border, no shadow; `onTap` → `InkWell` clipped to the radius.
- `AppListRow({required String title, String? subtitle, IconData? icon, Widget? leading, Widget? trailing, bool chevron = false, VoidCallback? onTap, Color? titleColor})` — height 56 (64 with subtitle), horizontal padding 16, leading icon 22 `textMuted` (or `leading` widget, e.g. a thumb), gap 14, `kRowTitleStyle`/`kRowSubtitleStyle` one line each, trailing then chevron (`chevron_right_rounded` `textMuted`).
- `AppListGroup({required List<Widget> children})` — one `SurfaceCard(padding: EdgeInsets.zero)` with `Divider(height: 1, thickness: 1, color: AppColors.border, indent: 52)` between children.
- `AppSwitch({required bool value, required ValueChanged<bool>? onChanged})` (in `app_list_row.dart`) — Material `Switch`: active track white, active thumb black, inactive track `border`, inactive thumb `textMuted`, no outline.
- `EmptyState({required IconData icon, required String title, String? body, String? actionLabel, VoidCallback? onAction})` — centred column, padding 32, icon 48 `textFaint`, gap 16, title Poppins 17/700 centred, body Mulish 14 `textMuted` centred, action = `SecondaryButton(expand: false)` when both action fields are set.
- `const kMetaSeparator = '  ·  '` (Home's separator, so Home is unchanged); `String capitaliseType(String raw)` — trimmed; empty → empty; contains an upper-case letter → unchanged; length ≤ 3 → all upper (`tv` → `TV`, `ona` → `ONA`); else first letter upper (`series` → `Series`); `MetaLine(List<String?> parts, {int maxLines = 1})` — joins the non-empty trimmed parts with `kMetaSeparator`, Mulish 13/600 `textMuted`, ellipsis; all empty → `SizedBox.shrink()`.
- `spotlightMeta` passes the type through `capitaliseType` (spec bug 8: the preview sheet's lower-case "series").
- `FilterPill({required String label, required VoidCallback? onTap, bool selected = false, IconData? trailing, IconData? leading, bool filled = false})` — `filled` rest = `surface` fill, transparent border; `leading` icon 16 before the label (gap 6); `onTap == null` → no gesture detector and no `button` semantics (a display-only pill). Selected unchanged (white fill, black text).

- [ ] **Step 1: Failing tests** (`test/ui_kit_test.dart`, `MaterialApp` host):
  - `SectionHeader(title: 'Synopsis')` → text style family `Poppins`, size 17, weight w700, colour `AppColors.text`; no `See all`; with `onSeeAll` → tapping `See all` calls it; `trailing: Text('9')` renders after the title.
  - `PrimaryButton(label: 'Play', onPressed: () {})` → the `FilledButton`'s resolved background `Colors.white`, foreground `Colors.black`, rendered height 44; `compact: true` → 36; `onPressed: null` → background `Colors.white.withValues(alpha: 0.38)`; `loading: true` → one `CircularProgressIndicator`, tap does nothing. `SecondaryButton` → background `Colors.white.withValues(alpha: 0.2)`, foreground white.
  - At `textScaler: TextScaler.linear(1.3)` in a 160 px wide box, `PrimaryButton(label: 'Continue · Chapter 1234 · p 37')` → no overflow exception (Review Focus 2).
  - `SurfaceCard` → a `DecoratedBox`/`Material` with colour `AppColors.surface` and radius 12; `onTap` fires on tap.
  - `AppListRow(title: 'Downloads')` → height 56; with `subtitle` → 64; `icon` colour `AppColors.textMuted` size 22; `chevron: true` → `Icons.chevron_right_rounded`; tap fires `onTap`. `AppListGroup` of 3 rows → 2 `Divider`s with `indent: 52`, colour `AppColors.border`.
  - `AppSwitch(value: true)` → resolved track colour white, thumb black.
  - `EmptyState(icon: Icons.bookmark_border, title: 'Nothing saved yet', body: 'Tap My List on any title to keep it here.', actionLabel: 'Browse Home', onAction: cb)` → icon size 48 colour `textFaint`, all texts present, tapping `Browse Home` calls `cb`; without `actionLabel` → no `SecondaryButton`.
  - `capitaliseType('series') == 'Series'`, `('tv') == 'TV'`, `('ONA') == 'ONA'`, `('Movie') == 'Movie'`, `('') == ''`. `MetaLine(['2024', null, '', 'Series'])` shows `2024  ·  Series`; `MetaLine([null, ''])` → `SizedBox.shrink` (Review Focus 3).
  - `FilterPill(label: 'Dub 1', onTap: () {}, filled: true)` → fill `AppColors.surface`, border transparent; `selected: true` → fill white, label black; `leading: Icons.check` → icon before the label; `onTap: null` → no `GestureDetector` above the pill.
  - `home_billboard_test.dart`: `spotlightMeta` of an item with `type: 'series'`, 19 eps → `Series  ·  19 eps`.
- [ ] **Step 2:** `flutter test --concurrency=1 test/ui_kit_test.dart` → FAIL (missing files).
- [ ] **Step 3:** Implement the kit; replace every `HomeRowHeader(` with `SectionHeader(` (same arguments) and delete `HomeRowHeader`; rewrite the two Home buttons as wrappers; `capitaliseType` in `spotlightMeta`.
- [ ] **Step 4:** Target test PASS; full suite green (existing Home tests — `See all`, `In My List`, `spotlightMeta` — unchanged in behaviour); `flutter analyze` ≤ 119.
- [ ] **Step 5:** `git checkout -- linux macos windows`; commit `feat(ui): shared section header, buttons, card, rows, empty state and meta line`.

### Task 2: Shared kit, part 2 — page app bar, sheet, poster card/grid/row; Home posters switched

**Files:**
- Create: `lib/widget/ui/page_app_bar.dart`, `lib/widget/ui/app_sheet.dart`, `lib/widget/ui/poster_card.dart`
- Modify: `lib/app/modules/HiAnimeHome/views/home_header.dart` (move `headerSolidity` + `kHeaderFadeDistance` to `page_app_bar.dart`; re-export them with `export 'package:suraj_anime/widget/ui/page_app_bar.dart' show headerSolidity, kHeaderFadeDistance;` so existing imports keep working)
- Modify: `lib/app/modules/HiAnimeHome/views/home_row.dart` (`HomePosterCard` draws a `PosterCard`; `homePosterSize`, `kHomePosterGap`, `kHomeCaptionHeight` become forwards to `posterSize`, `kPosterGap`, `kPosterCaptionHeight`)
- Test: `test/ui_kit_page_test.dart`

**Interfaces — Consumes:** Task 1 tokens, `SectionHeader`. **Produces:**
- `PageAppBar({required String title, List<Widget> actions = const [], Widget? leading, bool? showBack, String? caption, ScrollController? transparentUntilScroll})` implements `PreferredSizeWidget` (56, or 72 with `caption`). Solid `background`, no gradient/glass/elevation, `SystemUiOverlayStyle.light`. Back = `IconButton(Icons.arrow_back_rounded, white, tooltip 'Back')` → `Navigator.maybePop` (shown when `showBack ?? ModalRoute.of(context)?.canPop`). Title `kPageTitleStyle` left-aligned, one line ellipsis; `caption` under it in `kCaptionStyle`. Actions are white 24 icons in 48 targets (callers pass `IconButton`s). With `transparentUntilScroll`, it is meant to sit in a `Stack` over the page: it paints its own status-bar strip (height `MediaQuery.paddingOf(context).top`) plus the 56 bar, as a `ColoredBox(key: PageAppBar.backgroundKey, color: background.withValues(alpha: headerSolidity(scroll)))` over a black 60%→0 scrim that fades out as solidity rises (Home header behaviour). Spec bug 2.
- `class AppSheet { static Future<T?> show<T>(BuildContext context, {String? title, required Widget child}) }` → `showModalBottomSheet<T>` with `backgroundColor: AppColors.surfaceElevated`, top radius 16, `isScrollControlled: true`, body `SafeArea(top: false, child: Column(min: [AppSheetHandle(), title row (Poppins 17/700, padding 16 20 16 8), Flexible(child)]))`. `AppSheetHandle()` — 36×4 `textFaint` radius 2, 8 px top/bottom margin; public so sheets that build their own frame (comments) use the same handle.
- `Size posterSize(BuildContext c)` (112×160 / 140×200 / 160×228, moved from `homePosterSize`), `const kPosterGap = 8.0`, `const kPosterCaptionHeight = 28.0`, `const kPosterAspect = 0.70`.
- `PosterCard({required String imageUrl, required String title, required VoidCallback onTap, double? width, double? height, Widget? badge, Widget? overlay, VoidCallback? onLongPress})` — image box radius 6, `surface` behind, `CachedNetworkImageProvider` with `maxWidth/maxHeight` from the slot (`(400 * w / 180)`, `(570 * w / 180)` as today; from `LayoutBuilder` width when `width` is null), empty URL → surface only; `badge` at left 6 / bottom 6; `overlay` stacked over the image (progress bar, remove button); title under it Mulish 12/600 `textMuted`, one line, 6 gap. Without `width/height` the image is `AspectRatio(kPosterAspect)` filling the width.
- `int posterGridColumns(BuildContext c)` → compact 3, medium 4, expanded 6. `PosterGrid({required List<SmallAnimeDetail> items, required void Function(SmallAnimeDetail) onTap, bool showBadges = false, EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 8, 16, 16), bool shrinkWrap = false, ScrollPhysics? physics, ScrollController? controller, Widget Function(SmallAnimeDetail item)? overlayBuilder})` — a `GridView.builder` (so it can sit directly in a `SmartRefresher`), crossAxisSpacing 8, mainAxisSpacing 16, `mainAxisExtent = tileWidth / kPosterAspect + kPosterCaptionHeight` from the `LayoutBuilder` width; badge `LanguageBadge(catalogueOfItem(item))` when `showBadges`.
- `PosterRow({required String title, required List<SmallAnimeDetail> items, required void Function(SmallAnimeDetail) onTap, bool showBadges = false, VoidCallback? onSeeAll})` — `HomeRow` layout (gutter, `SectionHeader`, horizontal `ListView.builder` of `posterSize` cards); empty → `SizedBox.shrink()`.
- `PosterGridPlaceholder({int count = 12})` — non-scrolling grid of `surface` radius-6 boxes in `PosterGrid`'s shape with a 12 px caption bar; no shimmer.

- [ ] **Step 1: Failing tests** (`test/ui_kit_page_test.dart`):
  - `Scaffold(appBar: PageAppBar(title: 'Settings'))` → title style Poppins 20/700 white, its `Text` left edge ≤ 72 px (left-aligned, spec bug 9: not centred); no back button at a root route; pushed route → tooltip `Back` present, tap pops.
  - 200-char title at 1.3× text scale in 360 px → no overflow (Review Focus 2). `caption: '1.2 GB'` → caption visible, `preferredSize.height == 72`.
  - Transparent mode (Review Focus 4 / bug 2): `MediaQuery(padding: top 24)`, a `Stack` of a 3000 px `ListView(controller: s)` and `PageAppBar(transparentUntilScroll: s)`; at offset 0 the `PageAppBar.backgroundKey` box colour alpha 0; after `s.jumpTo(200)` alpha 1.0 and the box's rect is `top 0, height ≥ 24 + 56`.
  - `AppSheet.show(ctx, title: 'Reading mode', child: Text('x'))` → sheet `Material` colour `surfaceElevated`, one `AppSheetHandle` (36×4), title Poppins 17/700, `x` visible.
  - `PosterCard(imageUrl: '', title: 'Naruto', width: 112, height: 160, onTap: cb)` → no exception, a `ColoredBox(AppColors.surface)`, title `textMuted` 12; tap → `cb` (Review Focus 3). `badge` shown only when passed.
  - `posterGridColumns` at widths 360 / 700 / 1000 → 3 / 4 / 6. `PosterGrid` of 7 items at 360 px wide → first image box width/height ≈ 0.70; tapping item 4's title calls `onTap` with item 4.
  - `PosterRow(items: [])` → `SizedBox.shrink`; with items → `SectionHeader` with the title.
  - Home unchanged: `HomePosterCard` still renders a 112×160 image on a phone and tapping still opens the preview (existing `home_rows_test.dart` passes untouched).
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement; move `headerSolidity`; make `HomePosterCard` a `PosterCard(badge: showBadges ? HomeBadges(card: card) : null, onTap: () => showHomePreview(card))`. **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(ui): page app bar, sheet and poster card/grid/row`.

### Task 3: Anime detail page

**Files:**
- Create: `lib/app/modules/AnimeDetail/views/anime_detail_hero.dart`
- Modify: `lib/app/modules/AnimeDetail/views/anime_detail_view.dart`, `anime_detail_skeleton.dart`
- Modify: `lib/widget/latestEpisodeContainer.dart` (extract the `dropViewAndOpen` branch into public `void replaceAnimeDetail(SmallAnimeDetail item)`; `LatestEpisodeContainer` calls it)
- Modify: `lib/widget/genre_list.dart` (genres plain `textMuted`, no red, no dots)
- Test: `test/anime_detail_hero_test.dart`

**Interfaces — Consumes:** `PageAppBar(transparentUntilScroll)`, `PrimaryButton`, `SecondaryButton`, `MetaLine`, `capitaliseType`, `SectionHeader`, `SurfaceCard`, `AppListGroup`, `PosterRow`, `LanguageBadge`. **Produces:**
- `List<String> detailMetaParts(Anime a, {required int seasonCount})` — in order: `capitaliseType(a.type)`, `'$seasonCount Seasons'` when > 1, `'${a.totalEpisodes} eps'` when > 0, `'${a.subbedEpisodes} Sub'` when > 0, `'${a.dubbedEpisodes} Dub'` when > 0, `a.duration`, `a.quality`, `a.ageRating` (empties dropped).
- `AnimeDetailHero({required String imageUrl, required String title, CatalogueId? language, required List<String> metaParts, required List<String> genres, Widget? play, required Widget myList, bool tablet = false})` — art card inset 16, radius 14, height `min(width × 1.32, 58% screen height)` (art only, nothing drawn on it), then `LanguageBadge` (when `language != null`), title Poppins 26/800 `text` max 3 lines, `MetaLine(metaParts)`, genres joined `' · '` `textMuted` one line, `play` full width, 10 gap, `myList` full width. Tablet: art left (40% width), the rest right.

- [ ] **Step 1: Failing tests** (`test/anime_detail_hero_test.dart`, plain inputs, no controller):
  - `detailMetaParts(Anime(type: 'series', totalEpisodes: 19, ageRating: '13+' …), seasonCount: 1)` → `['Series', '19 eps', '13+']`; `seasonCount: 2` → `'2 Seasons'` second; an `Anime.empty()` → `[]`.
  - Hero with `title: 'The Bad Guys: Breaking In'` → the title's top edge is ≥ the art box's bottom edge (spec bug 1: title below the art, never over it); title style Poppins 26/800 `AppColors.text`; genres `Comedy · Heist · Kids` in `textMuted`; no `Text` in the hero has colour `AppColors.brand`.
  - `language: CatalogueId.hindi` → one `LanguageBadge`; null → none. `genres: []` → no genre line, no exception (Review Focus 3).
  - Art height at 360×780 → 360 − 32 = 328 wide × 1.32 = 433 (< 58% × 780 = 452); at 360×600 → capped to 348.
  - `play: PrimaryButton(label: 'Play', loading: true, onPressed: null)` → spinner visible, tap no-op.
  - `replaceAnimeDetail` is a thin move of existing code (verified on device in Task 11).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement in `anime_detail_view.dart`:**
  - Page `AppColors.background` everywhere: delete `_buildBackgroundContainer` and its `dominantColor` `Positioned.fill` (the controller field stays; nothing reads it in the view).
  - `_buildAppBar()` → `PageAppBar(title: '', transparentUntilScroll: controller.scrollController, actions: [search IconButton (same `Get.back(); Get.to(SearchViewPage…)` call), bell IconButton (`notifications_active_rounded` / `notifications_none_rounded`, white, same `toggleNotification`)])`. The `appBarColor` Rx is no longer read.
  - `_buildMainLatestPost` → `AnimeDetailHero`; delete `_glassmorphicTag` (type/status move into `MetaLine`/Details). `play` = `PrimaryButton(icon: Icons.play_arrow_rounded, label: 'Play', loading: disabled, onPressed: …)` only under today's condition (`watchUrl != '' && (seasonList.isNotEmpty || totalEpisodes > 0)`), same `mainPost.seasonList = …; Get.toNamed(Routes.WATCH_ANIME, arguments: [smallAnimeDetail, mainPost])`. `myList` = `Obx` → `SecondaryButton(icon: isFavorite ? Icons.check_rounded : Icons.add_rounded, label: isFavorite ? 'In My List' : 'My List', onPressed: controller.toggleFavorite)`. `NextEpisodeReleaseCounter` stays under the buttons.
  - `information(...)`: rating + comments in one `AppListGroup` holding `Padding(RatingControls(..., color: AppColors.gold))` and `CommentSummaryCard(...)` (same arguments, still mounted through loading). `CommentSummaryCard`'s `_accent` → `AppColors.text`; its greys → `textMuted`/`textFaint`.
  - `_loadedDetailCards`: chips card deleted (its facts are in `detailMetaParts`); `SectionHeader('Synopsis')` + synopsis `kBodyStyle` 4 lines with a `More`/`Less` `TextButton` (`textMuted`) when longer; `SectionHeader('Details')` + plain two-column rows (label 96 px `textMuted` 14, value `text` 14) for Status, Aired, Premiered, Studio, then Producers as `textMuted` text joined `' · '`. No icons, no glass. Keep the `AnimatedSwitcher`/skeleton swap and `FadeInUp` stagger.
  - "Recommended" → `PosterRow(title: 'More like this', items: controller.recommendedList, onTap: replaceAnimeDetail)`.
  - `anime_detail_skeleton.dart`: `surface` blocks matching the new layout (art block, three text bars 60%/40%/50%, 44 px button bar ×2); no shimmer.
  - `GenreListWidget`: plain `textMuted` names joined by `' · '`, same tap behaviour (manga callers keep `isManga`, which no longer changes the colour).
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(detail): title and actions below the art, calm sections`.

### Task 4: My List tab

**Files:**
- Modify: `lib/app/modules/SmallAnimeListGrid/views/small_anime_list_grid_view.dart` (delete `_GlassAppBar` and `GlassmorphicContainer`)
- Modify: `lib/app/modules/SmallAnimeListGrid/controllers/small_anime_list_grid_controller.dart` (`title = 'My List'`)
- Modify: `lib/app/views/views/profile_summary_card.dart` (surface card, white numbers)
- Test: `test/my_list_view_test.dart`

**Interfaces — Consumes:** `PageAppBar`, `SurfaceCard`, `PosterCard`, `posterGridColumns`, `kPosterAspect`, `kPosterCaptionHeight`, `AppListRow`, `EmptyState`, `bottomNavClearance`.

- [ ] **Step 1: Failing tests** (`test/my_list_view_test.dart`; fake `LocalStorageService` as in `home_rows_test.dart` with `myAnimeList`, `removeAnimeFromList`, `reArrangeAnimeList`; `SmallAnimeListGridController` put; `ProfileSummaryCard` replaced via a registered fake `ProfileController` exposing `displayName`, `favouriteCount`, `historyCount`, `profileRevision`, `user == null` — or, if `ProfileController` cannot be faked, test the card and the body separately):
  - Empty list → `Nothing saved yet`, `Tap My List on any title to keep it here.`, `Browse Home`; tapping it calls `Get.find<HomeScreenController>().changePage(0)` (register a real `HomeScreenController`, assert `currentIndex.value == 0` after setting it to 2).
  - App bar title `My List`, left-aligned (bug 9); actions tooltips `Change View`, `Downloads`, `Settings`.
  - No `RadialGradient` / `LinearGradient` decoration anywhere in the tab.
  - Grid mode, 2 items → 2 `PosterCard`s inside a `ReorderableGridView`; the remove button (tooltip `Remove from list`) opens the dialog: `AlertDialog` background `surfaceElevated`, `Yes` text colour `AppColors.danger`; `Yes` → `removeAnimeFromList` called with that item. List mode → `AppListRow`s with a 48×68 thumb and the same remove button.
  - Bottom padding of the scroll view ≥ `kBottomNavHeight` with `padding.bottom 0` on a phone (Review Focus 4).
  - `ProfileSummaryCard` stat numbers colour white, Poppins 17/700; card fill `surface`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement:** `Scaffold(backgroundColor: AppColors.background, appBar: PageAppBar(title: controller.title, showBack: false, actions: [view toggle, downloads, settings]))` (same handlers). Body: `ProfileSummaryCard` (now `SurfaceCard` look: avatar 48, name Mulish 16/700, subtitle `textMuted`, stats white Poppins 17/700 + `textMuted` labels, chevron), then the list. Grid: `ReorderableGridView.builder` keeps `onReorder: reorderList`, delegate columns `posterGridColumns(context)`, spacing 8/16, `mainAxisExtent` from `kPosterAspect` + `kPosterCaptionHeight`; tile = `PosterCard(overlay: remove button top-right — black 50% circle 24, `Icons.close` 14, tooltip `Remove from list`, onTap: same `Get.to(AnimeDetailView…)`)`. List: `ReorderableListView.builder` of `AppListRow(leading: 48×68 radius 6 thumb, title, subtitle: capitaliseType(type ?? ''), trailing: IconButton(delete_outline_rounded textMuted, tooltip `Remove from list`))`. Keys stay `ValueKey(title)`. Both lists pad bottom `bottomNavClearance(context) + 16`. Delete dialog: `surfaceElevated`, radius 16, `No` `textMuted`, `Yes` `danger`; same remove + `AppNotice`. Empty → `EmptyState(Icons.bookmark_border_rounded, …)`. The optional `All · Sub/Dub · Hindi` filter is **not** added (decision: it would complicate reordering).
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(my-list): plain page, poster grid, real empty state`.

### Task 5: Search, View all and the shared grid

**Files:**
- Create: `lib/widget/ui/app_search_field.dart`
- Modify: `lib/app/modules/search/views/search_view.dart` (delete its `AnimatedBackground`, `_buildGlassAppBar`, `_AnimatedGridItem`)
- Modify: `lib/app/modules/view-more/views/view_more_view.dart`
- Modify: `lib/widget/small_anime_list_grid_view.dart` (same class and constructor; draws `PosterGrid`)
- Test: `test/search_restyle_test.dart`

**Interfaces — Produces:** `AppSearchField({required TextEditingController controller, ValueChanged<String>? onChanged, String hint = 'Search anime', bool autofocus = false, bool enabled = true, List<TextInputFormatter>? inputFormatters, double height = 44})` — `surface` fill, radius 8, no border; focused border 1 px `Colors.white.withValues(alpha: 0.4)`; prefix `search_rounded` `textMuted` 20; hint `textFaint`; text Mulish 15/600 white; a clear `×` (`close_rounded` `textMuted`, tooltip `Clear`) only while text is non-empty → clears and calls `onChanged('')`. **Consumes:** `PosterGrid`, `PosterGridPlaceholder`, `PageAppBar`, `SectionHeader`, `AppListRow`, `EmptyState`, `openAnimeDetail`.

> Search: restyle this branch's current `search_view.dart` and keep its current behaviour. The user's uncommitted edits to this file in `D:\surajanime` are reconciled at merge time, not here.

- [ ] **Step 1: Failing tests** (`test/search_restyle_test.dart`):
  - `AppSearchField`: fill `surface`, radius 8, hint colour `textFaint`; typing `nar` shows the clear button; tap it → empty text and `onChanged('')`.
  - `SmallAnimeListGridView(animeList: 4 items, …)` → one `PosterGrid`, 4 `PosterCard`s, badges only when `showBadges`.
  - Search page with a fake `SearchViewController` (`GetxController implements SearchViewController` + `noSuchMethod`, providing `searchController`, `animeList`, `recentSearches`, `genre`, `chip`, `note`, `isLoading`, `showBadges`, `attach/detachRefreshController`): recents `['naruto']` → `SectionHeader` `Recent searches`, `Clear all` in `textMuted`, an `AppListRow` titled `naruto`; tapping it calls `searchFromRecent('naruto')`, its `×` calls `removeRecentSearch('naruto')`. No `LinearGradient` decoration on the page.
  - Query `zzz`, empty results, not loading → `No matches for "zzz"` and `Try another spelling or switch to All.`.
  - Results → `PosterGrid` inside the `SmartRefresher`; tapping a poster opens the detail (use `openAnimeDetailOverride` to capture the item).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement:**
  - Search: `Scaffold(backgroundColor: background)`, top row (`SafeArea`, padding 8 16 16 8): back `IconButton(arrow_back_rounded, white, tooltip 'Back', onPressed: Get.back)` + `Expanded(AppSearchField(...))` with today's `autofocus`, `enabled`, `onChanged` and hint logic (`Get.arguments == null && text.isEmpty ? 'Search anime' : '${Get.arguments ?? ''}'`). Chip row (`FilterPill`s) stays. Genre-searching state unchanged. Empty recents → `EmptyState(Icons.search_rounded, title: 'Search anime', body: 'Start searching for your favorite anime!')`. Results → `PosterGrid(items: controller.animeList, showBadges: controller.showBadges, onTap: openAnimeDetail)`; loading spinner white. `_AnimatedGridItem` and its entrance animation are dropped.
  - View all: `Scaffold(background, appBar: PageAppBar(title: controller.title))`; gradient and glass container deleted; pill row unchanged; `SmartRefresher` directly holds the content; loading with an empty list → `PosterGridPlaceholder()`; empty → `EmptyState(Icons.movie_filter_outlined, title: 'No anime found')`; list → `SmallAnimeListGridView` (now `PosterGrid`).
  - `SmallAnimeListGridView` → `PosterGrid(items: animeList, showBadges: showBadges, shrinkWrap: true, physics: const BouncingScrollPhysics(), onTap: (i) => Get.to(() => AnimeDetailView(), binding: AnimeDetailBinding(), arguments: i))` — the same tap as today. (Also restyles Watch history, which uses this widget.)
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(search): plain search field, list recents, poster grid; View all restyled`.

### Task 6: Manga home and manga detail

**Files:**
- Modify: `lib/app/modules/manga_home/views/manga_home_view.dart`, `lib/app/modules/manga_shared/manga_widgets.dart`
- Modify: `lib/app/modules/manga_detail/views/manga_detail_view.dart`, `chapter_list.dart`, `readlist_sheet.dart`
- Modify: `lib/app/data/manga/manga_models.dart` (`MangaContinueEntry.chapterLabel`)
- Test: `test/manga/manga_models_test.dart`, `test/manga/manga_home_test.dart`, `test/manga/manga_detail_test.dart` (new cases; existing keys `manga-continue-row`, `manga-streak-chip`, `read-tick-<id>` are kept)

**Interfaces — Consumes:** `SectionHeader`, `PageAppBar` look, `posterSize`, `FilterPill(filled)`, `MetaLine`, `PrimaryButton`/`SecondaryButton`, `AppSheet`. **Produces:**
- `MangaSectionHeader({required String title, Widget? trailing})` draws a `SectionHeader` (the coloured bar and the `accent` parameter go; update every call site).
- `MangaRail` tiles sized by `posterSize(context)` (112×160 phone).
- `MangaContinueEntry.chapterLabel`: empty **or `'0'`** → `Continue` (spec bug 7, "Ch 0"); the reader keeps saving what it saves (the zero comes from upstream and is out of scope).
- `MangaChapterTile` keeps its constructor; draws the episode-row mapping (below).

- [ ] **Step 1: Failing tests:**
  - models: `MangaContinueEntry(slug: 's', title: 't', thumbnail: '', chapterId: 'c', chapterNumber: '0', page: 6, totalPages: 37).positionLabel == 'Continue · p 7/37'`; `chapterNumber: '12'` → `Ch 12 · p 7/37`.
  - manga home (existing harness with `FakeMangaApi`): the `Manga` title colour `AppColors.text`, Poppins 20/700; history and search icons white; section headers are `SectionHeader`s (no 4 px coloured bar `Container`); continue card caption colour `textMuted`; genre row items are `FilterPill(filled: true)`; long-press a continue card → an `AppSheetHandle` appears (sheet via `AppSheet`) and `Remove` still removes.
  - manga detail: title Poppins 24/800; the read button is a `PrimaryButton` with today's label (`Start reading · Ch 1` etc.), the latest button a `SecondaryButton` (`Latest · Ch 112`) and both still call `onRead` as today; genre chips are `FilterPill`s with the same tap; the status is a display-only `FilterPill(filled: true, onTap: null)`; a read chapter shows `read-tick-<id>` in `textMuted`; the continue chapter has a 3 px `brand` left bar and `surface` fill; the readlist sheet shows an `AppSheetHandle`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement:**
  - Manga home: `_MangaTitle` white Poppins 20/700; app-bar icons white; `MangaSectionHeader` → `SectionHeader`; `MangaContinueCard` radius 6, position caption `kCaptionStyle` (`textMuted`), red 3 px progress bar kept; `_StreakChip` → `surface` pill (radius 17, no coloured border), text `text`/`textMuted` as today, emoji kept; `_GenreRow` → `FilterPill(label, filled: true, onTap: same Get.toNamed(Routes.MANGA_BROWSE…))` (no colour cycling); `_confirmRemove` → `AppSheet.show` with `AppListRow`s (Details `textMuted` icon, Remove `danger` title), same actions.
  - Manga detail: title 24/800; `_StatusPill` → `FilterPill(filled: true, onTap: null)`; `_MetaChip`s → one `MetaLine`; `_ReadButtons` → `PrimaryButton` (same icon/label/handler) + `SecondaryButton` for latest (same rule: only when it goes elsewhere); `_genreChip` → `FilterPill(filled: true)`; `_Synopsis` header → `SectionHeader('Synopsis')`, body `kBodyStyle`, `More` `textMuted`; `_ActionButton`s icons white, labels `textMuted`.
  - Chapter list: range pills (`on ? brand`) → `FilterPill`; `MangaChapterTile` → height ≥ 56, leading 40 px column with the chapter number (`chapterNumberOf(chapter)` formatted like `_numText`, blank when null) Poppins 17/700 `textMuted`, title `text` (read → `textMuted`), subtitle `textMuted`, read tick `check_rounded` 18 `textMuted` (same key), continue → `surface` fill + 3 px `brand` left bar (no `brandSoft`, no red text), download button icons `textMuted`; same `onTap`/`trailing`.
  - Readlist and comments sheets: `showReadlistSheet` → `AppSheet.show`; status colours keep their meaning but the selected row uses a white check.
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(manga): home and detail on the shared parts; no more "Ch 0"`.

### Task 7: Manga reader chrome, reading history, manga downloads

**Files:**
- Modify: `lib/app/modules/manga_reader/views/manga_reader_view.dart` (chrome and sheets only)
- Modify: `lib/app/modules/manga_history/views/manga_history_view.dart`, `lib/app/modules/manga_downloads/views/manga_downloads_view.dart`
- Modify: `lib/app/modules/manga_shared/manga_widgets.dart` (`MangaEmptyState` delegates to `EmptyState`)
- Test: `test/manga/manga_reader_test.dart`, `test/manga/manga_history_test.dart`, `test/manga/manga_downloads_test.dart` (new cases)

**Interfaces — Consumes:** `AppSheet`, `AppListRow`, `AppSwitch`, `PageAppBar`, `EmptyState`.

- [ ] **Step 1: Failing tests:**
  - reader: top-bar title Poppins 15/700, chapter caption Mulish 12 `textMuted`; the page `Slider`'s `activeColor == AppColors.brand`, `thumbColor == Colors.white`; opening reader settings shows an `AppSheetHandle` and `AppSwitch`es (not brand-thumbed switches); the selected reading mode row has a white `check_rounded`, not brand; toggling a switch still changes the same setting as today.
  - history: `PageAppBar` titled `Reading history`; empty → `EmptyState` with `Nothing read yet`; a tile shows a 40×56 cover thumb and the red progress bar; `Remove from history` still removes.
  - downloads: `PageAppBar`; downloading label colour `textMuted` (not rose), failed `danger`, done `textMuted` `Saved`; `Read offline` icon white; `Delete all` still asks and deletes.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement:** reader keeps its black scrims and every gesture; title/caption styles; both `Slider`s `activeColor: brand, thumbColor: white, inactiveColor: Colors.white24`; settings sheet (`showModalBottomSheet` at the settings button) → `AppSheet.show(title: 'Reader settings', …)` with `AppListRow(trailing: AppSwitch)` rows and mode rows with a white check; chapter picker and the page sheet → `AppSheet`, selected row white check on `surface`. History and downloads: `PageAppBar(title: <today's title>)`, rows on `AppListRow` metrics with cover thumbs, `MangaEmptyState` → `EmptyState`. No reading-UX change.
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(manga): reader chrome, history and downloads on the shared parts`.

### Task 8: Settings, watch history, downloads, comments sheet

**Files:**
- Modify: `lib/app/modules/settings/views/settings_view.dart` (delete its `AnimatedBackground`, `_buildGlassAppBar`, `_buildGlassContainer`), `lib/app/views/views/profile_header.dart` (surface card, white stats)
- Modify: `lib/app/modules/watch_anime_history/views/watch_anime_history_view.dart`
- Modify: `lib/app/modules/downloads/views/downloads_view.dart` (drop `_bg`)
- Modify: `lib/app/views/views/comments_sheet.dart`
- Test: `test/settings_restyle_test.dart`, `test/downloads_restyle_test.dart`, `test/manga/manga_comments_sheet_test.dart` (new cases)

**Interfaces — Consumes:** `PageAppBar`, `AppListGroup`, `AppListRow`, `AppSwitch`, `FilterPill`, `SurfaceCard`, `SectionHeader`, `EmptyState`, `AppSearchField`, `AppSheet`, `AppSheetHandle`. **Produces:** `SettingsSection({required String title, required List<Widget> rows})` (public, in `settings_view.dart`) — caption `kGroupCaptionStyle`, 24 top / 8 bottom, then `AppListGroup(children: rows)`.

> Settings: restyle this branch's current `settings_view.dart` and keep its current behaviour. The user's uncommitted edits to this file in `D:\surajanime` are reconciled at merge time, not here.

- [ ] **Step 1: Failing tests:**
  - `SettingsSection(title: 'Playback', rows: [AppListRow(title: 'A'), AppListRow(title: 'B')])` → caption Mulish 13/700 `textMuted`, one `AppListGroup`, one divider.
  - Settings player selector widget (extract `_buildPlayerSelector` as public `PlayerSelector({required PlayerPreference value, required ValueChanged<PlayerPreference> onChanged})`) → two `FilterPill`s `Native (recommended)` / `Web player`, the current one selected, tapping the other calls `onChanged` with it.
  - Downloads (existing `manga_downloads_test.dart` harness / fake `DownloadsController`): scaffold colour `AppColors.background`; `PageAppBar` titled `Downloads` with the storage caption when bytes > 0; the search field is an `AppSearchField` with hint `Search downloads…`; filters are `FilterPill`s `All` / `Ready` / `In progress` / `Failed`; no downloads → `EmptyState` `No downloads yet`; a failed row's status text colour `danger`.
  - Comments sheet (existing signed-out harness): sheet frame colour `surfaceElevated` with an `AppSheetHandle`; the signed-out text unchanged; sort chips are `FilterPill`s; send icon white when enabled, `textFaint` when disabled.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement:**
  - Settings: `Scaffold(background, appBar: PageAppBar(title: 'Settings'))`; `ProfileHeader` first (kept component; card → `surface` radius 12, stats white); each `_buildSectionTitle` + `_buildGlassContainer` pair → `SettingsSection`; `ListTile`s → `AppListRow` (icons `textMuted`, chevrons), `_buildSwitchTile` → `AppListRow(trailing: AppSwitch)`; Go VIP keeps the gold `workspace_premium` icon; clear-data, delete account, logout → `AppListRow(titleColor: AppColors.danger)` with the same confirm dialogs (dialogs `surfaceElevated`, confirm text `danger`); `_MoreAppsSection` gradient → `SurfaceCard`. Every handler and visibility rule (store-available VIP block, notification toggles) unchanged.
  - Watch history: `PageAppBar(title: 'Watch history', actions: [IconButton(clear_all_rounded, tooltip 'Clear history')])`; the confirm becomes an `AlertDialog` (`surfaceElevated`, `Cancel` `textMuted`, `Delete All` `danger`) running the same `clearMyWatchHistory()` + `AppNotice`; grid stays `SmallAnimeListGridView` (now `PosterGrid`; decision: the history model has no per-item progress, so the spec's fallback applies); empty → `EmptyState(Icons.history_rounded, title: 'No history yet')`.
  - Downloads: `background`; `_Header` → `PageAppBar(title: 'Downloads', caption: used > 0 ? formatBytes(used) : null)`; `_SearchBar` → `AppSearchField(hint: 'Search downloads…')`; `_FilterChips` → `FilterPill`s; `_AnimeSection` → `SectionHeader(title, trailing: count text + the `Delete all` IconButton)`; `_EpisodeRow` → `AppListRow` metrics (leading thumb/`_LeadingIcon`, title, `_StatusLine` `textMuted`, failed `danger`) with a 2 px `brand` `LinearProgressIndicator` under the row while active; `_EmptyState`/`_NoResults` → `EmptyState` (same copy); `MangaDownloadsSection` header → `SectionHeader('Manga')`; `_accent` uses → `text`/`textMuted`, `_ready` green → `textMuted`.
  - Comments sheet: frame `surfaceElevated`, top radius 16, `AppSheetHandle`; header icon `textMuted`, title Poppins 17/700 (the caller's title text is kept); avatar 36, name Mulish 14/700 `text` (VIP: name `text` + the gold `_vipTag`), time `textFaint`, body Mulish 14 `text`; like icon 18 `textMuted`, liked `brand`; reply/action text `textMuted`; sort `ChoiceChip`s → `FilterPill`; composer field `surface` radius 20, send icon white / `textFaint` disabled; spoiler/report menu (`showModalBottomSheet` at the overflow) → `AppSheet.show`. No behaviour change.
  - Login/onboarding: untouched (decision below).
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(ui): settings, history, downloads and comments on the shared parts`.

### Task 9: Bottom navigation bar

**Files:**
- Create: `lib/app/modules/home_screen/views/app_bottom_nav.dart`
- Modify: `lib/app/modules/home_screen/views/home_screen_view.dart` (bar + rail colours), `lib/app/modules/HiAnimeHome/views/hi_anime_home_view.dart` (bottom spacer), `lib/app/modules/manga_home/views/manga_home_view.dart` (`_bottomInset`)
- Test: `test/app_bottom_nav_test.dart`; `test/home_unified_view_test.dart` (spacer expectation)

**Interfaces — Consumes:** `kBottomNavHeight`, `bottomNavClearance`. **Produces:** `AppBottomNav({required int currentIndex, required ValueChanged<int> onTap})` — destinations `Home` (`home_outlined`/`home_rounded`), `Manga` (`menu_book_outlined`/`menu_book_rounded`), `My List` (`bookmark_border_rounded`/`bookmark_rounded`); opaque `ColoredBox(AppColors.background)` (alpha 1.0), no rounded corners, top `BorderSide(color: AppColors.border, width: 1)`; height `kBottomNavHeight + MediaQuery.paddingOf(context).bottom`; icon 24; labels on all three; selected = icon + label `text`, Mulish 12/700, plus a 16×3 `brand` bar radius 2 under the icon (`ValueKey('navMarker')`); unselected = `textMuted` icon + Mulish 12/600 label; `currentIndex` ≥ 3 (Settings) → nothing selected; `Semantics(selected:)` per item; each item ≥ 48 px wide tap target.

- [ ] **Step 1: Failing tests:** index 0 → exactly one `navMarker` under `Home`, `Home` label white w700, `Manga` label `textMuted`; tap `Manga` → `onTap(1)`; index 3 → no marker; bar colour alpha 1.0 and no `ClipRRect` (spec bug 3); height 64 with `padding.bottom 0`, 64 + 24 with 24. `home_unified_view_test.dart`: the spacer height becomes `kBottomNavHeight + 0 + 16`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement:** `bottomNavigationBar: Obx(() => AppBottomNav(currentIndex: controller.currentIndex.value, onTap: controller.changePage))`; `extendBody: true` stays (Home's header/billboard layout depends on it) and every tab clears the bar with `bottomNavClearance`: Home spacer `context.isWideDevice ? 24 : bottomNavClearance(context) + 16`, manga `_bottomInset` → `widget.embedded ? bottomNavClearance(context) : 0`, My List already does (Task 4). Rail: `backgroundColor: background`, selected icon/label `text`, unselected `textMuted`, `indicatorColor: AppColors.surface`. Delete `_buildNavBar`/`_navItem` and the `line_icons` import if unused.
- [ ] **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(nav): opaque bottom bar with labels and a red marker`.

### Task 10: Watch page around the player (last code task)

**Files:**
- Create: `lib/app/utils/episode_title.dart`
- Create: `lib/app/modules/watch-anime/views/download_tile_state.dart`
- Create: `lib/app/modules/watch-anime/views/watch_page_parts.dart` (`NowPlayingBlock`, `WatchActionTile`)
- Modify: `lib/app/modules/watch-anime/views/watch_anime_view.dart`, `lib/app/modules/watch-anime/views/episode_card.dart`, `lib/app/views/views/episode_comment_ticker.dart` (colours only)
- Modify: `lib/app/utils/scroll_safety.dart` (`listScrollTarget`)
- **Not touched:** `watch_player.dart`, `playback/`, `watch_anime_controller.dart` (row height stays `kEpisodeRowHeight` = 68).
- Test: `test/episode_title_test.dart`, `test/download_tile_state_test.dart`, `test/watch_page_parts_test.dart`, `test/pane_scroll_target_test.dart` (new cases)

**Interfaces — Consumes:** `FilterPill(filled)`, `SectionHeader`, `SecondaryButton(compact)`, `SurfaceCard`, `MetaLine`, `LanguageBadge`, `AppSearchField`. **Produces:**
- `String episodeDisplayTitle(Episode ep, {required String showTitle})` — `raw = ep.title?.trim() ?? ''`; `fallback = ep.order == null ? 'Episode' : 'Episode ${ep.order}'`; empty → fallback; if `showTitle.trim()` is non-empty and `raw.toLowerCase()` starts with it lower-cased **and** the next char is absent or not a letter/digit, then `rest` = the remainder with leading `[\s:\-–—·|]` stripped; `rest` empty or equal to `'${ep.order}'` → fallback; else `rest`. Otherwise `raw`.
- `String nowPlayingLine({String? seasonLabel, Episode? episode, required String showTitle})` — parts: season (`'S$n'` when `seasonLabel` is all digits, else the label as is, omitted when null/empty), `'E${order}'` (omitted when null), and `episodeDisplayTitle(...)` only when it differs from `'Episode ${order}'`; joined with `kMetaSeparator`.
- `enum DownloadTone { normal, muted, danger }`; `class DownloadTileState { final IconData icon; final String label; final String? caption; final double? progress; final bool active; final DownloadTone tone; }`; `DownloadTileState downloadTileState({required bool preparing, DownloadItem? item, double progress = 0, required bool downloadable, required bool vip, required int freeUsedToday})` — same branch order as today's `_DownloadBar`: preparing → `hourglass_top_rounded`, `Preparing`, active; done → `download_done_rounded`, `Saved`; downloading → `downloading_rounded`, `'${(p * 100).round()}%'`, progress `p > 0 ? p : null`, active; fetching → `Preparing`, active; queued → `Queued`, active; paused → `download_rounded`, `Paused`; failed → `refresh_rounded`, `Retry`, danger; not downloadable → `file_download_off_rounded`, `Unavailable`, muted, caption `Download not available on this server`; idle → `download_rounded`, label `vip ? 'Download' : left > 0 ? '$left left' : 'Download'` where `left = (DownloadService.kFreeDownloadsPerDay - freeUsedToday).clamp(0, 99)`, caption (non-VIP, `left == 0`) `Daily free limit reached · Go VIP for unlimited`.
- `double? listScrollTarget({required double listTop, required int index, required double rowHeight, required double viewport, required double maxExtent, required double pixels})` — `paneScrollTarget(index, rowHeight, viewport, maxExtent: maxExtent, pixels: pixels - listTop)` shifted by `+ listTop` and clamped to `0 … maxExtent`; null when `listTop` is non-finite or the pane function returns null.
- `NowPlayingBlock({required String title, required String line, CatalogueId? language, Widget? trailing})` — padding 16 12 16 4; title Poppins 18/700 `text` max 2 lines; second row `MetaLine([line])` + `LanguageBadge` + `Spacer` + `trailing` (the ad-free chip).
- `WatchActionTile({required IconData icon, required String label, required VoidCallback? onTap, Color iconColor = Colors.white, double? progress, bool active = false})` — 64 tall, icon 24 centred, label Mulish 12 `textMuted` one line; `active` → a 32 px `CircularProgressIndicator(value: progress, strokeWidth: 2, color: AppColors.brand)` ring around the icon.

- [ ] **Step 1: Failing tests:**
  - `episodeDisplayTitle` (Review Focus 5): show `The Bad Guys: Breaking In`, title `The Bad Guys: Breaking In 1`, order 1 → `Episode 1` (spec bug 4); title `The Bad Guys: Breaking In - The Heist` → `The Heist`; title `The Bad Guys: Breaking In` → `Episode 1`; show `One`, title `OnePiece Special` → unchanged (word boundary); show `Naruto`, title `A New Day` → `A New Day`; empty title, order 7 → `Episode 7`; empty title, null order → `Episode`; matching is case-insensitive.
  - `nowPlayingLine(seasonLabel: '1', episode: Episode(order: 1, title: 'Episode 1'), showTitle: 'X')` → `S1  ·  E1`; with title `Nora Inu` → `S1  ·  E1  ·  Nora Inu`; `seasonLabel: null` → `E1`; `episode: null` → `''`.
  - `downloadTileState`: every branch above (label, tone, active, caption) including `freeUsedToday: 1` non-VIP → `2 left`, `freeUsedToday: 3` → `Download` + the limit caption, VIP → `Download`, no caption; downloading at 0.45 → `45%`, progress 0.45.
  - `listScrollTarget(listTop: 600, index: 0, rowHeight: 68, viewport: 500, maxExtent: 2000, pixels: 0)` → a target that puts row 0 (at 600) a third down (≈ 433); row already in view → null; `listTop: double.nan` → null.
  - `NowPlayingBlock(title: 'The Bad Guys: Breaking In', line: 'S1  ·  E1', language: CatalogueId.hindi)` → title Poppins 18/700, one `LanguageBadge`; 1.3× text scale in 360 px → no overflow.
  - `WatchActionTile(active: true, progress: 0.45)` → a `CircularProgressIndicator` with value 0.45 and colour `AppColors.brand`; tap → `onTap`.
  - `EpisodeCard` (no `AdsService`/`GlobalSettingsProvider` registered → free, no ad-free window), `animeTitle: 'The Bad Guys: Breaking In'`: an episode `order: 9` not current → leading `9` Poppins 17/700 `textMuted`, trailing `lock_rounded` size 18 colour `textFaint`, title `Episode 9`; current → `surface` fill, a 3 px `brand` left bar, `Playing` in `brand`, no lock; `isWatched` (not current, locked) → title colour `textMuted` and the lock still shown (decision: tap cost wins over the watched tick), unlocked + watched (current excluded; e.g. via ad-free window) → `check_rounded` `textMuted`; `isFiller` → a `Filler` caption in `AppColors.warning`; tapping the row calls `loadVideoLink` (Review Focus 1). No `Colors.redAccent` anywhere.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3: Implement in `watch_anime_view.dart`** (structure of `_PhoneBody`, the Flex, child 0 and the two-pane rail unchanged):
  - Upright slivers in order: `NowPlayingBlock` (title `controller.mainAnime.title`, line `nowPlayingLine(seasonLabel: seasonList.length > 1 ? (selectedSeason.value?.season ?? selectedSeason.value?.title) : null, episode: currentPlayingEpisode.value, showTitle: mainAnime.title)`, language `catalogueOfItem(controller.shortAnimeDetail)`, trailing `_AdFreeChip` drawn as gold text Mulish 12/600, same text and timer), `_ServerButtons`, `_EpisodeEngagementBar`, `_EpisodeHeader`, `_SeasonSelector`, `_EpisodeNavBar`, `_EpisodeJumpField` (split out of `_EpisodeHeader`), the list. Two-pane: the player pane's `ListView` starts with the same `NowPlayingBlock`; the rail keeps `_SeasonSelector`, `_EpisodeHeader(showFiller: true)`, jump field, list. Page/rail colours `background`; `_surface` strips go (sections sit on the page).
  - `_ServerButtons`: caption `Servers` (`kCaptionStyle`, padding 16 8 16 4), then one horizontal row of `FilterPill(filled: true, label: '$prefix ${s.label}', selected: …, onTap: onServerSelected)` for sub, dub, raw in that order; `_TryAnotherServerHint` → `arrow_upward_rounded` 14 + caption `textMuted` (same timer logic and copy); `_AdFreeChip` moves to `NowPlayingBlock`.
  - Action card: `_EpisodeEngagementBar` keeps every rule (party live → `PartyChatPanel`; no episode/target → nothing). It draws one `SurfaceCard(padding: zero)` with: a row of `WatchActionTile`s — Download (only when `controller.downloadsSupported`; state from `downloadTileState(... vip: viewerIsVip(), freeUsedToday: downloads.freeDownloadsUsedToday.value)`, `onTap: controller.onDownloadBarTap`, `danger` tone → icon `danger`, muted → icon `textFaint`) and Watch party (only when `!inRail && watchPartyFeatureEnabled()`; `groups_rounded` in `partyAccent`, label `Watch party`, same `CreatePartySheet.showForEpisode(...)`); the download caption (when non-null) as `kCaptionStyle` under the tiles; a divider; the rating row `RatingControls(targetType: 'episode', compact: true, color: AppColors.gold)`; a divider; `EpisodeCommentTicker` (same arguments). `_DownloadBar` and `_EngagementCard`'s frame are deleted. Decision: Rate and Comments are **not** separate tiles (see decisions).
  - `episode_comment_ticker.dart`: `_accent` → `AppColors.text` for `Show`, greys → `textMuted`/`textFaint`; behaviour (hide eye, open sheet, rotation) unchanged.
  - `_EpisodeHeader`: `SectionHeader(title: 'Episodes', trailing: Row[count text `textMuted` (`'$episodeTotal'` or `'$total / $episodeTotal'`, same rule), when `viewerIsVip()` a gold `VIP · all unlocked` caption, rail-only Filler/Auto skip pills, grid toggle `IconButton` (white, same semantics labels `Show as list`/`Show as grid`), sort `FilterPill(filled: true, label: _ascending ? 'Oldest' : 'Newest', trailing: Icons.arrow_drop_down_rounded, onTap: _toggleSort)`])`; same sort and search code.
  - `_EpisodeJumpField`: `AppSearchField(height: 40, hint: 'Jump to episode…', inputFormatters: [FilteringTextInputFormatter.digitsOnly], controller: controller.searchController, onChanged: (v) => controller.applyFilters(search: v))`.
  - `_SeasonSelector`: `FilterPill(filled: true)` per season (same label and `onSeasonSelected`). `_EpisodeNavBar`: horizontal row — when `showFiller`, `FilterPill(label: 'Filler', selected: showFiller.value, filled: true, onTap: toggleFiller)` and `FilterPill(label: 'Auto skip', selected: autoSkip.value, filled: true, onTap: toggleAutoSkip)`; at the right end `SecondaryButton(compact: true, expand: false, icon: Icons.skip_previous_rounded, label: 'Prev E${prev.order}')` and `SecondaryButton(compact: true, expand: false, icon: Icons.skip_next_rounded, label: 'Next E${next.order}')`, each only when that episode exists, same `getEpisodeInfo`. `_FillerChip`/`_AutoSkipChip` deleted.
  - `_episodeSliver`: rows pass `animeTitle: controller.mainAnime.title`; loading spinner white; empty → `textMuted` `No episodes found`. `_EpisodeGridTile`: number Poppins 17/700, lock `textFaint`, current → white 1 px outline + 2 px `brand` underline, filler caption `warning`; same tap and semantics.
  - `EpisodeCard({..., String animeTitle = ''})` → the row mapping tested above inside `kEpisodeRowHeight`; title via `episodeDisplayTitle`; same `onTap`. VIP: no per-row crown (it moved to the header).
  - Scroll the playing episode into view (spec bug 5): `_WatchScrollBody` becomes a `StatefulWidget` with a `GlobalKey` on the jump-field sliver. Once per page — the first frame where `filteredEpisodes` is non-empty, `currentPlayingEpisode` is set and the list is in rows mode — and after each `_toggleSort`, compute `listTop` = the scroll offset of the jump field's bottom edge (`position.pixels` + its offset inside the viewport + its height) and `animateTo(listScrollTarget(...))` (400 ms, easeOut) when non-null. Never on an episode change, so "pressing play puts you at the top" (`scrollToTop`) is untouched; the player is outside this scroll view, so it cannot be scrolled away.
  - Player-loading black box / thin red bar (spec bug 6): drawn inside `watch_player.dart`, so **not** in this task — the player plan's Task 3 replaces it with the white 2 dp ring. Check it on device in Task 11 **after the player plan lands**; if it still shows, it goes back to the player plan.
- [ ] **Step 4:** PASS + full suite + analyze (existing watch/party/up-next/server tests unchanged).
- [ ] **Step 5:** Commit `feat(watch): now-playing block, server pills, action card and quiet episode rows`.

### Task 11: On-device verification

**Files:** none in the repo (screenshots to the session scratchpad). Fixes found here are TDD'd and committed in the owning task's style.

- [ ] **Step 1:** Nothing else running; `flutter build apk --release`; `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe -s emulator-5554 install -r build\app\outputs\flutter-apk\app-release.apk` (AVD `noon_test` is running); `adb -s emulator-5554 logcat -c`; launch `com.surajanime.watch`.
- [ ] **Step 2:** Screenshot (`adb -s emulator-5554 exec-out screencap -p > <scratchpad>\restyle-<screen>.png`) and read each: Home (no visual change except the bottom bar: opaque, labels, red marker, nothing showing through), preview sheet (`Series` capitalised), detail page at the top and scrolled (title below the art, white Play, status-bar strip painted), More like this, My List grid + list + empty state, search (recents, results, no results), View all, Manga home (no coloured bars, white title, `Continue · p n/m` instead of `Ch 0`), manga detail + chapter list, manga reader chrome + settings sheet, reading history, manga downloads, settings, watch history, downloads, comments sheet, watch page (now-playing block, server pills, action card, episode rows reading `Episode n` with the number column, the playing row scrolled into view on open with `Newest` sort), and — once the player plan has landed — the player-loading state.
- [ ] **Step 3:** Never tap ads, `Watch ad`, VIP/purchase buttons, ratings or comment posting. If an episode is behind the unlock gate, use an already-unlocked/watched one or stop and ask the user. Only open sheets (comments, readlist) to look.
- [ ] **Step 4:** `adb -s emulator-5554 logcat -d | findstr /i "FATAL"` → empty; `findstr /i "flutter.*Exception"` → nothing new. Fix anything the screenshots show (TDD, committed in the owning task's style).
- [ ] **Step 5:** Full suite + analyze ≤ 119; `git checkout -- linux macos windows`; if any fixes were made they are already committed; report the screenshots' paths.
