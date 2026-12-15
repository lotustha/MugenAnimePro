# Manga (own scraper + mugen_app feature port) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Suraj Anime gets a full manga section — the same features as `D:\Mugen Pro\mugen_app`'s manga — served entirely by Suraj's own PHP backend, which scrapes mangabats.com, instead of any third-party API.

**Architecture:** `index.php` gains a mangabats scraper (cached on disk like the Hindi scraper, adult titles filtered) and per-user manga tables (progress, streak, readlist) in the shared MySQL DB. The Flutter app gets a GetX port of mugen_app's manga screens that talks only to `serverConfig.hindiAnimeApi` through the existing `ApiServiceProvider.dioExternalServer`. The JSON the PHP returns uses the field names of mugen_app's `lib/models/manga.dart`, so the ported model parsers stay nearly verbatim.

**Tech Stack:** PHP 8 + mysqli + `simple_html_dom`/DOMDocument (backend); Flutter, GetX, GetStorage, Dio, cached_network_image (app). New app packages: `scrollable_positioned_list`, `screen_brightness`, `gal`, `flutter_cache_manager`.

**Spec:** No separate spec. Decisions made with the user on 2026-12-01 (recorded below) are the spec. Reference implementation: `D:\Mugen Pro\mugen_app` (manga code: `lib/models/manga.dart`, `lib/data/manga_repo.dart`, `lib/data/manga_recommend.dart`, `lib/features/manga/*`, `lib/features/downloads/manga_downloads_screen.dart`, `lib/core/image_headers.dart`, `lib/core/volume_keys.dart`, tests `test/manga_*_test.dart`).

## Decisions (the spec)

1. Manga content source: **scrape mangabats.com from `index.php`** — no Mugen API, no MangaDex.
2. Reading data (progress, history, continue, streak, readlist, notify, comments) lives in **NooN's shared PHP backend**, keyed by Firebase `uid` like favourites and comments are today.
3. Feature set: **everything mugen_app's manga has** — home (continue + streak, trending, latest, recommendations, genres, infinite popular grid), browse/search with filters, detail (banner, continue CTA, synopsis, genres, chapter list with sort/filter/100-ranges, also-like rail, readlist status/score/notify, comments, share), reader (vertical / paged LTR / paged RTL with per-title + type-based defaults, fit-width, auto-advance, pinch-zoom with pan, tap zones, volume-key paging, brightness, keep-screen-on, long-press save/share page, next-chapter prefetch, end card, progress saving), history, offline chapter downloads.
4. Manga is reached from a **third bottom-nav tab, "Manga"** on `HomeScreenView`.

## Global Constraints

- Backend files: `D:\surajanime\index.php`, `D:\surajanime\corn.php`. Do NOT deploy to the VPS — deploying is the user's call after review.
- Upstream: `https://www.mangabats.com`. Every upstream request sends a mobile Chrome User-Agent. The search JSON endpoint additionally needs `X-Requested-With: XMLHttpRequest` and `Referer: https://www.mangabats.com/` (403 without). Chapter images on `*.2xstorage.com` need `Referer: https://www.mangabats.com/` (403 without).
- mangabats rate-limits (HTTP 429 after ~10 rapid requests). Every scraper read goes through the disk cache; on any upstream failure (429, 5xx, timeout, empty parse) serve the stale cache if one exists.
- Adult filter: titles in genres `adult`, `smut`, `hentai`, `mature`, `ecchi`, `pornographic`, `erotica`, `sexual-violence` must never be returned by any endpoint.
- New PHP tables use the `Hindi` suffix convention (`mangaProgressHindi`, `mangaReadDaysHindi`, `mangaReadlistHindi`), `ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4`, created lazily with `CREATE TABLE IF NOT EXISTS` like `commentBansHindi`.
- PHP JSON envelope for all new endpoints: success `{"success":true,"data":<payload>}`, failure `{"success":false,"message":"..."}` (plus `"unavailable":true` where stated).
- POST endpoints read JSON bodies and authenticate with the existing `commentAuthUid($postData)`; GET endpoints take `uid` in the query string and validate it with the same `^[a-zA-Z0-9_-]+$` pattern the `/user?uid=` route uses. No DELETE verbs (see the `/comments/remove` note in index.php) — removals are POSTs.
- Flutter: GetX MVC module layout (`bindings/ controllers/ views/`), `fenix: true` on controllers, `flutter analyze` clean before every commit, never edit `lib/generated/locales.g.dart`, never import from `lib_refrence/`.
- mugen_app's `shared_preferences` usage becomes `GetStorage`; Riverpod providers become GetX controllers/services; go_router calls become `Get.toNamed`.
- No paywall on chapters (mugen_app's 402 "locked" pane is not ported — Suraj's server never locks). Ads behaviour is unchanged.

## Review Focus

1. A title that is adult but has never been crawled into the blocklist is opened from search → detail and chapter endpoints must refuse it (`unavailable:true`) and add it to the blocklist. Test in Task 2.
2. mangabats returns 429 or an HTML challenge page mid-session → endpoints answer from stale cache, never a fatal or an empty-but-"success" payload that overwrites good cache. Test in Task 1.
3. A chapter id containing `/` (ids are `<slug>/<chapter-slug>`) round-trips through query strings and GetStorage keys unmangled. Test in Task 1 (PHP) and Task 4 (Dart).
4. Signed-out user (no Firebase uid) opens manga → catalogue and reader work; progress, readlist and comments degrade silently to local-only / hidden, no error toasts. Test in Task 4.
5. Reader opened offline on a downloaded chapter → pages load from disk with no network call. Test in Task 10.

---

### Task 0: Workspace + local PHP

- [ ] **Step 1:** Create a worktree on branch `feat/manga` from `master` HEAD (`superpowers:using-git-worktrees`). The user's uncommitted edits to `search_view.dart`, `settings_view.dart`, `watch_player.dart` stay in the main checkout, untouched.
- [ ] **Step 2:** Install portable PHP 8.3 CLI (`winget install PHP.PHP.8.3` — only after the user approves) and confirm `php -v` and `php -m | grep -iE "dom|curl|mbstring"`.

### Task 1: PHP mangabats scraper + catalogue endpoints

**Files:**
- Create: `manga_scraper.php` (pure parsers + fetch/cache), required from `index.php` via `require_once __DIR__ . "/manga_scraper.php";`
- Modify: `index.php` (routes in the `switch` near line 204)
- Create fixtures: `test/fixtures/mangabats/{newest,detail,chapter,chapters_api,search}.{html,json}` (copy from the scratchpad captures; refetch `detail`/`chapter` for `solo-leveling` if needed)
- Test: `test/php/manga_scraper_test.php` (plain PHP asserts, run with `php test/php/manga_scraper_test.php`, exit code 0 = pass)

**Interfaces — Produces (HTTP, consumed by Task 4):**

| Route | Payload `data` |
|---|---|
| `GET /manga/home` | `{trending:[Card], recent:[Card], imageHeaders}` — trending = `/genre/all?type=topview&state=all&page=1`, recent = `type=latest` page 1 |
| `GET /manga/popular?page=N` | `{data:[Card], pagination:{current_page,last_page}, imageHeaders}` from `type=topview` |
| `GET /manga/search?q=&genre=&status=&type=&page=N` | same shape as popular. Non-empty `q` → search JSON (`/home/search/json?searchword=<alias>`), one page, `last_page:1`. Empty `q` → listing `/genre/<slug>?type=latest&state=<all|ongoing|completed>&page=N`; slug = first of `genre` (comma list), else `type` (`manhwa`/`manhua`/`webtoons`), else `all`. Neither → `{success:false}` HTTP 400 |
| `GET /manga/genres` | `{genres:[String]}` — curated constant: Action, Adventure, Comedy, Drama, Fantasy, Harem, Historical, Horror, Isekai, Josei, Martial Arts, Mecha, Mystery, Psychological, Romance, School Life, Sci-Fi, Seinen, Shoujo, Shounen, Slice of Life, Sports, Supernatural, Tragedy. Name → slug: lowercase, spaces → `-` |
| `GET /manga/detail?slug=` | `{slug,title,title_alter,thumbnail,status,author,updated,views,genres:[String],description,type,chapters:[Chapter],imageHeaders}` |
| `GET /manga/chapter?id=<slug>/<chapter-slug>` | `{id,title,images:[String],imageHeaders}` |

`Card = {id:<slug>, slug, title, thumbnail, status:'', latestChapter:{id:'<slug>/<chapter-slug>', number:'11', title}}`. `Chapter = {id:'<slug>/<chapter_slug>', number:'194.1', number_float:194.1, title:chapter_name, date:updated_at}` ordered newest first. `imageHeaders = {"Referer":"https://www.mangabats.com/"}`.

Parsing notes (verified against the live site 2026-12-01):
- Listing card: `div.list-comic-item-wrap` → `a.list-story-item` (`href` …`/manga/<slug>`, `img[src]`), `h3 > a` title, `a.list-story-item-wrap-chapter` (`href` …`/manga/<slug>/<chapter-slug>`, text "Chapter 11 With the Tower…"). Last page: `a.page_last` text `Last(4084)`.
- Detail: `.manga-info-pic img[src]`; `ul.manga-info-text` → `h1`, `h2.story-alternative` (strip `Alternative :`), `li` starting `Author(s) :`, `Status :`, `Last updated :`, `View :`; `li.genres a` (trimmed text); description = `#contentBox` text minus its `h2`. Chapters: `GET /api/manga/<slug>/chapters?limit=100&offset=K` → `data.chapters[]{chapter_name,chapter_slug,chapter_num,updated_at}`, follow `data.pagination.has_more`, cap 40 pages.
- Chapter: `div.container-chapter-reader > img[src]` in document order.
- Search alias = PHP port of the site's `change_alias` in `/js/fsearch.js`: lowercase, every char in `!@%^*()+=<>?/,.:;' "&#[]~-$_` → `_`, collapse `_+`, trim `_`. Response items `{name,slug,thumb,chapterLatest,author}`.

Cache: `cache/manga/<kind>/<md5>.json`. TTLs: home/popular/search/listing 30 min, detail 6 h, chapter images 7 days. A parse that yields zero items or a non-200 is a failure: serve stale, don't overwrite.

- [ ] **Step 1: Write failing parser tests** in `test/php/manga_scraper_test.php`:
  - `mangaParseListing(file_get_contents(newest.html))` returns 24 cards; card 0 equals `['slug'=>'winning-with-drawings','title'=>'Winning With Drawings','thumbnail'=>'https://img-r1.2xstorage.com/thumb/winning-with-drawings.webp','latestChapter'=>['id'=>'winning-with-drawings/chapter-11','number'=>'11', …]]`; `mangaParseLastPage(...) === 4084`.
  - `mangaParseDetail(detail.html)` → `title==='Winning With Drawings'`, `title_alter==='그림으로 승부'`, `status==='Ongoing'`, `genres===['Fantasy','Action']`, description starts with `A world invaded`.
  - `mangaParseChapterImages(chapter.html)[0] === 'https://img-r1.2xstorage.com/winning-with-drawings/11/0.webp'`.
  - `mangaMapChapters(json_decode(chapters_api.json,true), 'solo-leveling')[0] === ['id'=>'solo-leveling/chapter-200','number'=>'200','number_float'=>200.0,'title'=>'Chapter 200','date'=>'2025-09-20T14:03:09.000000Z']`; a `chapter_num` of `194.1` gives `number==='194.1'`.
  - `mangaSearchAlias('Solo Leveling: Ragnarok!') === 'solo_leveling_ragnarok'`.
  - `mangaCachedFetch` with an injected fetcher that returns `[429,'']` and an existing stale cache file returns the stale payload and leaves the file unchanged.
- [ ] **Step 2:** `php test/php/manga_scraper_test.php` → FAIL (undefined function).
- [ ] **Step 3:** Implement in `manga_scraper.php`: `mangaParseListing(string $html): array`, `mangaParseLastPage(string $html): int`, `mangaParseDetail(string $html): array`, `mangaParseChapterImages(string $html): array`, `mangaMapChapters(array $apiJson, string $slug): array`, `mangaSearchAlias(string $q): string`, `mangaFetch(string $url, array $headers = []): array /* [status, body] */`, `mangaCachedFetch(string $kind, string $key, int $ttl, callable $produce): ?array` (`$produce` returns the payload array or null on failure).
- [ ] **Step 4:** Tests PASS.
- [ ] **Step 5:** Add the six routes to `index.php`'s switch (above the `/user` routes), each a thin handler `mangaHome()`, `mangaPopular()`, `mangaSearch()`, `mangaGenres()`, `mangaDetail()`, `mangaChapter()` in `manga_scraper.php`. Route regexes match the query-string style already used (`'#^/manga/detail\?#'` etc.). `slug` must match `^[a-z0-9-]+$`, chapter id `^[a-z0-9-]+/[a-z0-9-]+$`, else HTTP 400.
- [ ] **Step 6:** Smoke-test locally: `php -S 127.0.0.1:8080 index.php` (if index.php's DB connect blocks catalogue routes without MySQL, dispatch the manga routes before the DB connection is opened) then `curl "127.0.0.1:8080/manga/detail?slug=solo-leveling"` returns `success:true` with 200 chapters.
- [ ] **Step 7:** Commit `feat(manga-api): own mangabats scraper with cached catalogue endpoints`.

### Task 2: Adult-title filter

**Files:** Modify `manga_scraper.php`, `corn.php`; Test: extend `test/php/manga_scraper_test.php`.

**Interfaces — Produces:** `mangaIsBlocked(string $slug): bool`, `mangaBlock(string $slug): void`, `mangaFilterCards(array $cards): array`, `mangaCrawlAdult(int $maxPages): int` (returns pages fetched). Blocklist file `cache/manga/adult_slugs.json` (`{"slugs":{"<slug>":1}, "cursor":{"<genre>":<nextPage>}, "headDoneAt":<unix>}`), written atomically (temp file + rename).

- [ ] **Step 1: Failing tests:** `mangaFilterCards` drops a card whose slug is in the blocklist; `mangaDetailIsAdult(['genres'=>['Romance','Smut']]) === true`, `(['Action']) === false`, case-insensitive (`'MATURE'`).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement. Every list/search/home payload passes through `mangaFilterCards`. `mangaDetail` and `mangaChapter` (chapter: resolve the slug's cached detail first) return `{success:false, unavailable:true, message:'This title is not available.'}` HTTP 404 and call `mangaBlock` when the detail is adult. `mangaCrawlAdult`: for each blocked genre, fetch pages 1–2 (fresh additions) once per run, then continue the backfill cursor; 3 s sleep between requests; stop the run on the first 429.
- [ ] **Step 4:** Tests PASS.
- [ ] **Step 5:** In `corn.php`, call `mangaCrawlAdult(25)` once per cron run (after existing work, wrapped in try/catch so a manga failure never breaks episode alerts).
- [ ] **Step 6:** Commit `feat(manga-api): never serve adult titles`.

### Task 3: PHP reading-data endpoints + manga comments

**Files:** Create `manga_user.php` (required from index.php); modify `index.php` routes and `ratingTargetTypes()` (line ~2988); modify `corn.php` (new-chapter alerts). Test: `test/php/manga_user_test.php` against pure helpers.

**Interfaces — Produces (HTTP):**

| Route | Body / query | `data` |
|---|---|---|
| `POST /manga/progress` | `{uid,slug,chapterId,chapterNumber?,page,totalPages,completed?,title?,thumbnail?}` (page 0-based) | `{slug, chapterRead:bool /* first completion */, xpAwarded:0, streak:Streak}` |
| `GET /manga/continue?uid=&limit=20` | | `[Entry]` — latest row per slug, newest first, excluding titles whose latest row is the completed final chapter |
| `GET /manga/history?uid=&page=1` | | `{data:[Entry], hasNextPage}` 20 per page |
| `POST /manga/history/remove` | `{uid,slug}` | `{removed:int}` |
| `GET /manga/reads?uid=&slug=` | | `{chapterIds:[completed ids], last:{chapterId,page,totalPages}|null}` |
| `GET /manga/streak?uid=` | | `Streak = {current,best,todayDone,totalChaptersRead}` — a day counts when ≥1 chapter completed that day (server timezone) |
| `GET /manga/readlist?uid=` | | `{entries:[{mangaId,title,thumbnail,genres:[],status,chaptersRead,totalChapters,score,notify}]}` |
| `POST /manga/readlist` | `{uid,mangaId,status|null,title?,thumbnail?}` (`null` removes) | `{status}` |
| `POST /manga/readlist/score` | `{uid,mangaId,score:1-10|null}` | `{score}` |
| `POST /manga/readlist/notify` | `{uid,mangaId,notify:bool}` | `{notify}` |

`Entry = {slug,title,thumbnail,chapterId,chapterNumber,page,totalPages,updatedAt}`. Statuses: `reading, plan_to_read, completed, on_hold, dropped`.

- [ ] **Step 1: Failing tests** for pure helpers: `mangaStreakFromDays(['2026-11-28','2026-11-29','2026-11-30','2026-12-01'], '2026-12-01')` → `current 4, todayDone true`; gap `['2026-11-28','2026-11-30']` on `'2026-12-01'` → `current 1` (yesterday counts as alive), `todayDone false`; `best` is the longest run; `mangaValidReadStatus('on_hold') === true`, `('watching') === false`; score 0 or 11 rejected.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement helpers + handlers + lazy tables (`mangaProgressHindi` PK `(uid,slug,chapterId)` with KEY `(uid,updatedAt)`; `mangaReadDaysHindi` PK `(uid,day)`; `mangaReadlistHindi` PK `(uid,slug)` with `status, score TINYINT NULL, notify TINYINT DEFAULT 1, title, thumbnail, lastChapterSeen VARCHAR(191) NULL, updatedAt`). **Step 4:** PASS.
- [ ] **Step 5:** Comments: `ratingTargetTypes()` returns `['anime','episode','manga']`. Wherever comments resolve `targetTitle`/poster server-side for a target, add the `manga` branch using the cached `mangaDetail` (title + thumbnail); `targetId` is the slug. The `displayName` fallback stays as is.
- [ ] **Step 6:** New-chapter alerts in `corn.php`: for distinct slugs with `notify=1` in `mangaReadlistHindi`, read the cached-or-fresh chapter list (max 30 slugs per run, the same 429 stop), and when the newest chapter id differs from `lastChapterSeen`, send FCM to topic `manga_<slug with - → _>` via the existing sender in `fcm.php`, then store it. First sighting only records, never sends.
- [ ] **Step 7:** Commit `feat(manga-api): reading progress, streak, readlist, alerts and comments`.

### Task 4: Dart data layer

**Files:**
- Create: `lib/app/data/manga/manga_models.dart` (port of mugen_app `lib/models/manga.dart` + `ReadlistEntry` from `models/library.dart`; `MangaChapter.fromJson` keeps the translations branch harmlessly), `lib/app/data/manga/image_headers.dart` (port; the own-host exclusion list becomes empty), `lib/app/data/manga/manga_api.dart`, `lib/app/data/manga/manga_local.dart`
- Modify: `lib/app/controllers/initial_binding.dart` (or wherever services are put at startup) to `Get.put(MangaApi(), permanent: true)` and `Get.put(MangaLocal(), permanent: true)`
- Test: port `test/manga_models_test.dart` → `test/manga/manga_models_test.dart`; new `test/manga/manga_api_test.dart`

**Interfaces — Produces:**
- `class MangaApi extends GetxService` with the method names of mugen_app's `MangaRepo`: `popularPage({int page})`, `home()`, `searchPage(MangaSearchQuery, {int page})`, `genres()`, `detail(String slug)`, `chapterPages(String chapterId)`, `saveProgress(MangaProgressUpdate)`, `continueReading({int limit})`, `history({int page})`, `deleteHistory(String slug)`, `reads(String slug)`, `streak()`, `readlist()`, `setReadlistStatus(String slug, String status, {String? title, String? thumbnail})`, `removeFromReadlist(String slug)`, `setReadlistScore(String slug, int? score)`, `setReadlistNotify(String slug, bool notify)`, `static const readStatuses`. Paths map to Task 1/3 routes; envelope unwrapped once in a private `_data(Response)` that throws `MangaApiException(status, message, unavailable)`. Every user-data method returns null / no-op when `FirebaseAuth.instance.currentUser == null` and swallows failures (mugen_app's "progress is never worth an error" rule). Uses `Get.find<ApiServiceProvider>().dioExternalServer`.
- `class MangaLocal extends GetxService` (GetStorage box `'manga'`): `lastChapter(slug)/setLastChapter`, `localPosition(slug)/setLocalPosition(slug, MangaReadPosition)`, `readerMode(slug)/setReaderMode`, `globalReaderMode`, `fitWidth`, `autoAdvance`, `volumeKeys` getters/setters, `readlistCache` (offline/signed-out fallback list, also mirrors signed-in readlist for instant paint), `localHistory` (signed-out history, same `MangaContinueEntry` JSON).

- [ ] **Step 1:** Port the model tests verbatim (adjust import paths). Add `manga_api_test.dart`: with a Dio `HttpClientAdapter` stub — `detail('solo-leveling')` hits `/manga/detail?slug=solo-leveling`; `chapterPages('solo-leveling/chapter-200')` sends `id=solo-leveling%2Fchapter-200` and returns the image list; a `{success:false,unavailable:true}` 404 throws `MangaApiException` with `unavailable == true`; `saveProgress` with no signed-in user makes no request and returns null; `ImageHeaders.forUrl('https://img-r1.2xstorage.com/x.webp')` returns the Referer after a payload with `imageHeaders` is registered.
- [ ] **Step 2:** `flutter test test/manga` → FAIL. **Step 3:** Implement. **Step 4:** PASS + `flutter analyze` clean.
- [ ] **Step 5:** Commit `feat(manga): data layer against Suraj's own manga API`.

### Task 5: Pure reader + recommendation logic

**Files:** Create `lib/app/data/manga/reader_mode.dart`, `reader_extras.dart`, `reader_progress.dart`, `manga_recommend.dart`, `manga_shared.dart` (non-widget parts: `MangaReaderContext`, `chapterNumberOf`, oldest→newest sort, `openMangaReader` rewritten with `Get.toNamed`/`Get.offNamed`). Ports of the same-named mugen_app files with `SharedPreferences` → `MangaLocal`, Riverpod → plain constructor args. Test: port `manga_reader_extras_test.dart`, `manga_reader_progress_test.dart`, `manga_recommend_test.dart` into `test/manga/`.

**Interfaces — Produces:** same public names as mugen_app (`ReaderMode`, `resolveReaderMode`, `ReaderWakelock`, `tapTurnDelta`, `volumeKeyDelta`, `ReaderProgressSaver`, `verticalPageFromPositions`, `normalizeMangaTitle`, `filterRecommendations`, …). `ReaderProgressSaver` takes `Future<MangaProgressResult?> Function(MangaProgressUpdate)` = `MangaApi.saveProgress` and also writes `MangaLocal.setLocalPosition` on every flush.

- [ ] **Step 1:** Port tests. **Step 2:** Run → FAIL. **Step 3:** Port code. **Step 4:** PASS. **Step 5:** Commit `feat(manga): reader and recommendation logic`.

### Task 6: Shared widgets, manga home, browse/search, nav tab

**Files:**
- Create module `lib/app/modules/manga_home/` (binding, `MangaHomeController`, views `manga_home_view.dart`, `manga_browse_view.dart`, `manga_search_results.dart`), `lib/app/modules/manga_shared/` (`manga_widgets.dart`: `MangaCover` with `httpHeaders: ImageHeaders.forUrl(url)`, `MangaCardTile`, `MangaSectionHeader`, `MangaRail`, `MangaContinueCard`, `PagedController<T>` as a GetX controller)
- Modify: `lib/app/routes/app_routes.dart` + `app_pages.dart` (reuse `MANGA_HOME_PAGE`, `MANGA_DETAIL`, `READ_MANGA_PAGE`; add `MANGA_BROWSE`, `MANGA_HISTORY`, `MANGA_DOWNLOADS`; delete `MANGA_WATCHER_PAGE`), `lib/app/modules/home_screen/views/home_screen_view.dart` (both nav lists, lines ~45 and ~173: insert `Manga` between Home and My List, icon `Icons.menu_book_outlined`/`Icons.menu_book`, body `MangaHomeView`).
- Test: port `test/manga_home_test.dart` → `test/manga/manga_home_test.dart` (widget test with a fake `MangaApi`).

Port `features/manga/manga_screen.dart` layout and behaviour as-is: continue row + streak chip (hidden when nothing/unsupported), trending rail, latest rail, `_RecommendSection`, genre chips row, infinite popular grid, search box + filter sheet (type / status / genre — single genre, the site supports one), results with infinite scroll. Use Suraj's theme colours, not mugen_app's `core/theme.dart`.

- [ ] Steps: port test → FAIL → implement → PASS + analyze → commit `feat(manga): manga home, browse and search behind a Manga tab`.

### Task 7: Manga detail

**Files:** Create module `lib/app/modules/manga_detail/` (binding, `MangaDetailController`, `manga_detail_view.dart`, `chapter_list.dart`, `readlist_sheet.dart`, `manga_comments_sheet.dart`). Test: port `test/manga_detail_test.dart`.

Port `manga_detail_screen.dart` + `readlist_sheet.dart`. Continue CTA from `MangaApi.reads()` falling back to `MangaLocal.localPosition`. Readlist sheet/extras call `MangaApi` readlist methods; when signed out, tapping them routes to `Routes.LOGIN`. Notify toggle also (un)subscribes FCM topic `manga_<slug with - → _>` through `NotificationService`. Comments: reuse Suraj's `lib/app/views/views/comments_sheet.dart` with `targetType: 'manga'`, `targetId: slug` (extend its constructor if it only knows anime/episode). Share uses `share_plus` with the mangabats-independent deep link pattern Suraj already uses for anime (check `lib/app/utils` for the share helper). `unavailable` → the `_NoChapters`-style explanatory pane. Per-chapter download buttons are added in Task 10, not here.

- [ ] Steps: port test → FAIL → implement → PASS + analyze → commit `feat(manga): detail page with chapters, readlist and comments`.

### Task 8: Reader

**Files:** Create module `lib/app/modules/manga_reader/` (binding, `MangaReaderController`, `manga_reader_view.dart`, `zoomable_page.dart`, `page_long_press.dart`); `lib/app/utils/volume_keys.dart` (port of mugen_app `core/volume_keys.dart`); modify `android/app/src/main/kotlin/**/MainActivity.kt` (port the volume-key channel from mugen_app's `MainActivity.kt`, same channel name); `pubspec.yaml` (+ `scrollable_positioned_list`, `screen_brightness`, `gal`, `flutter_cache_manager`); `android/app/src/main/AndroidManifest.xml` only if `gal` needs a permission for API < 29. Delete `lib/app/modules/read_manga_page/` (the webview reader).

Port `manga_reader_screen.dart` fully (all three modes, per-title mode memory, fit width, auto-advance, zoom + pan only while zoomed, double-tap 2.5×, tap zones, volume keys, brightness slider, wakelock via `ReaderWakelock`, long-press save to gallery / share image, next-chapter prefetch through `CachedNetworkImageProvider` with headers, end card with next chapter, chapter-to-chapter via `Get.offNamed`, progress via `ReaderProgressSaver`). Drop `_ChapterLockedPane`. If `MangaProgressResult.toast` is null (always, Suraj has no XP) show nothing.

- [ ] **Step 1:** Widget test `test/manga/manga_reader_test.dart`: with a fake `MangaApi` returning 3 page URLs, the vertical reader builds 3 pages + end card; a volume-down event in paged mode advances the page index by 1; leaving the reader calls `saveProgress` once with the last visible page.
- [ ] Steps: FAIL → implement → PASS + analyze → `flutter build apk --debug` compiles (native channel) → commit `feat(manga): native reader with modes, zoom and volume-key paging`.

### Task 9: History + continue

**Files:** Create module `lib/app/modules/manga_history/` (binding, controller, view) — port `manga_history_screen.dart` (paged list from `MangaApi.history`, swipe/tap delete via `deleteHistory`; signed out → `MangaLocal.localHistory`). Link: "History" action on the manga home app bar and an entry in Settings next to Watch History.

- [ ] Steps: widget test (renders entries, delete removes row and calls API) → FAIL → implement → PASS + analyze → commit `feat(manga): reading history`.

### Task 10: Offline chapter downloads

**Files:** Create `lib/app/data/manga/manga_downloads.dart` (`MangaDownloads extends GetxService`), module `lib/app/modules/manga_downloads/` (port `manga_downloads_screen.dart`); modify `lib/app/modules/downloads/views/downloads_view.dart` (a "Manga" section listing downloaded titles) and Task 7's chapter list (download icons + download all); reader: when a chapter is downloaded, page sources are `File`s. Test: port `test/manga_download_test.dart`.

**Interfaces — Produces:** `MangaDownloads.enqueue(MangaDetail detail, String slug, List<MangaChapter> chapters)`, `status(String chapterId) -> Rx<MangaDlState>` (`queued|downloading(progress)|done|failed`), `localPages(String chapterId) -> List<File>?`, `delete(String chapterId)`, `titles() -> List<MangaDlTitle>`. Files under `getApplicationDocumentsDirectory()/manga/<slug>/<chapter-slug>/<NNN>.<ext>`, index in GetStorage box `'manga_dl'`. Downloads send the `ImageHeaders` Referer. One chapter at a time, 3 images in parallel, resumable (skip files already on disk).

- [ ] Steps: port test (+ "offline reader reads localPages with no network": fake Dio throws, reader still shows pages) → FAIL → implement → PASS + analyze → commit `feat(manga): offline chapter downloads`.

### Task 11: Remove the old in-app mangabats code + docs

**Files:** Delete `lib/app/data/manga_service_provider_provider.dart`, `lib/app/model/manga_{model,genre_model,image_model,chapter_result}.dart`; remove `dioManga`, `getMangaChapterList`, `getMangaDetails`, `getSearchMangaList*`, `getViewMoreMangaListExternalServer` from `api_service_provider.dart`; remove `myMangaList`/`myWatchedMangaHistoryList` and their methods from `storage_service_provider.dart` if nothing else reads them; drop `mangaServer`/`externalMangaServer` defaults only if no remaining reader. Update `CLAUDE.md` (Project Overview: manga from `index.php` scraper; Bottom Navigation: three tabs) .

- [ ] **Step 1:** `grep -rn "manga_service_provider\|manga_model.dart\|dioManga\|myMangaList" lib test` → no hits after the deletions.
- [ ] **Step 2:** `flutter analyze` clean, `flutter test` all green.
- [ ] **Step 3:** Commit `chore(manga): drop the dead mangabats-in-app code`.
