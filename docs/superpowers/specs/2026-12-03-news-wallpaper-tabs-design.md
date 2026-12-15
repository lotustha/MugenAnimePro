# News and Wallpapers tabs — design

Date: 2026-12-03. Asked by the user: "I think we should add one more menu and botton nav
bar … wallpaper? news?" → "4th tab add wallpaper, news" → on where the images come from:
"Noon app already has wallpaper section, can you check".

So: rebuild NooN's News and Wallpapers sections in Suraj Anime as two bottom-nav tabs,
fed by the same MugenStream API (`https://mugenstream.fun`). The bar becomes
**Home, Manga, News, Wallpapers, My List**; Settings stays a page reached from inside
other pages.

Every decision made on the user's behalf is marked **(my call)**. Endpoint facts below
were probed live on 2026-12-03 with a generic user agent.

**Revised 2026-12-03** after a critique whose findings were re-checked against the code,
the app's font files and the live server. The changes are listed in *Revision notes* at
the end.

**Revised again 2026-12-03 (second revision).** The first revision made the Wallpapers
tab wait for a server change (stored thumbnails and previews, called P1 there) and
shipped the tab switched off. The owner asked for a working Wallpapers tab now, and the
server will not be changed for it. The orchestrator measured an app-only route the same
day and made nine rulings, R1 to R9 (*Orchestrator rulings*, near the end). What
changed: a tile loads the small file its picture's host already publishes, in that
file's own shape, in a two-column masonry grid; the preview shows that thumbnail at once
and then loads the picture itself, and that one file is what Save, Share and Set use;
the tab is on unless Firestore turns it off. Decisions that come from a ruling are
marked **(ruling Rn)**. Where an older note further down disagrees with a ruling, the
ruling holds.

## Why

Suraj Anime has two reasons to open it today: watch and read manga. NooN had two more
daily-visit reasons, anime news and wallpapers, and the server that feeds them is the
user's own and still filling up (2,494 posts, 793 wallpapers, new posts every ~3 hours,
new wallpapers every 6). Both tabs were removed from Suraj on 2026-09-08 (`653a5da`)
together with their models, routes and API methods. The old code cannot simply be
restored: it is in the NooN "Kinetic" glass style the restyle just removed, it loads
full-size wallhaven originals (up to 20 MB, 10335×4134) into a grid, starts one video
player per live tile, opens articles in a webview whose URL now returns 404, and gates
every wallpaper action behind a rewarded ad.

## Goals

- Two new tabs in the bottom bar and the tablet rail: **News** and **Wallpapers**, each
  behind a remote switch (see *Remote switches*).
- Both look like the rest of the restyled app: `AppColors` palette, the shared kit in
  `lib/widget/ui`, white primary buttons, red only for progress and the selected nav item.
- **News:** newest post large, the rest as rows, headlines not cut; opens instantly from
  a cache, then refreshes; pull to refresh; endless scroll; an article page that renders
  the post body natively and safely, with Share and a prominent link to the source.
- **Wallpapers:** a two-column grid of small thumbnails that already exist where each
  picture is hosted (never the originals, never a resize made on request), every tile in
  the shape of its thumbnail, an All / Images / Live filter, endless scroll, a
  fullscreen preview, and three actions: **Set as wallpaper** (images), **Save** to the
  gallery, **Share**. Live wallpapers preview as a looping video and can be saved and
  shared. It works with the API exactly as it answers today.
- Neither tab does any network work until it is first opened.
- Callers name a tab (`HomeTab.news`), never a number. Outside `home_screen/` and the
  tests of the bar itself, nothing in `lib/` or `test/` refers to a tab by a bare index.

## Non-goals

- **No new ad placement of any kind.** No interstitial when an article opens (NooN had
  one), no rewarded gate on Save / Set / Share (NooN had one on each), no banner.
  **Saving, setting and sharing a wallpaper is free for everyone**, VIP or not.
- One new package, `flutter_staggered_grid_view` (pure Dart, no native code), for the
  wallpaper grid (ruling R3). One new Android permission (`SET_WALLPAPER`, a normal
  install-time permission with no prompt and no Play declaration form).
- **No server code and no server change.** mugenstream.fun is not in this repo, and the
  Wallpapers tab is built on the API as it answers today (ruling R1). What the server
  could add later is listed under *Server follow-ups*; none of it is waited for.
- No search in either tab **(my call)**: wallpaper titles are useless for it ("Anime
  wallpapers" ×397, Pinterest alt text), and news search is a follow-up
  (`GET /api/posts?search=` exists and pages).
- No categories or tags: the API returns `categories: []` and `tags: []` on every item.
- No setting of **live** wallpapers **(my call)**: that needs a `WallpaperService` of our
  own that decodes video on the home screen, 32 of the 64 clips are HEVC/AV1 that some
  phones cannot play, and only a third-party mp4 exists to feed it. Preview, Save video
  and Share cover it, and a live preview says so in words (Copy) instead of leaving the
  viewer to wonder where the Set button went.
- No push notifications for either tab (ruling R8): the `new_posts` and
  `new_wallpapers` FCM topics stay unsubscribed. About 8–20 posts land every 3 hours.
- No download / applied counters, shown or reported (see API).
- No favourites, no "related posts", no comments on news.
- No screen that lists hidden wallpapers. Hide has an Undo on its notice; after that it
  stays hidden on the device (Risks).
- Back button behaviour is unchanged **(my call)**: back on any tab still leaves the app.
- Settings stays in the page stack exactly as today **(my call)**. To be plain about it:
  nothing selects that page (there is no `changePage` to it; Settings opens as a pushed
  route from My List and from the profile card), so it is built at launch and
  unreachable. It is kept only to avoid churn; taking it out is a separate clean-up.
- The Poppins font is still not registered in `pubspec.yaml` (it predates this work; every
  `kDisplayFont` heading falls back to the system font). Not fixed here.

## Anti-goals (a failure even if it "works")

- A full-size original downloaded or decoded by the grid or a list for a picture whose
  host publishes a thumbnail (wallhaven and Pinterest both do). The picture itself is
  fetched once, when its preview is opened, and that one file serves the preview, Save,
  Set and Share.
- A wallpaper image that depends on `/_next/image` resizing it while the viewer waits
  (see *Why not the on-demand resizer*). The app never calls `/_next/image`.
- A tile or preview that is blank for good, or whose failed state looks the same as its
  loading state.
- A landscape picture cropped and enlarged into a portrait tile when a sharp thumbnail of
  its own shape exists; and, on a 1080-pixel-wide phone, a grid tile drawn at more than
  about 1.15× its thumbnail's own pixels. (Denser screens, and the few landscape
  pictures the app cannot recognise, are softer; the figures are under *Risks*.)
- A video player per grid tile.
- Remote HTML executed: no webview, no script, no iframe, no remote CSS; only `http` and
  `https` links ever open.
- News shown without its source link, or with the source link buried.
- NSFW content presented as vetted. The app **cannot guarantee** the catalogue is safe
  for work, and it **cannot filter**: the server imports wallhaven items automatically,
  and the API carries no rating, no tags and no categories (`tags` and `categories` were
  empty on every item; measured 2026-12-03, 108-item sample). A 30-item sample was all
  `purity: sfw` by wallhaven's own API, which is evidence, not a guarantee (the
  critique's sample of 32 was also all `sfw`, with four carrying tags such as `cleavage`
  or `swimwear`; not re-checked here). What the app does: it shows only what the server
  lists, shows no titles or descriptions from the third-party source, and gives the
  viewer **Hide this wallpaper** (on this device). **The remote switch
  `wallpapersEnabled: false` is the only brake** (*Remote switches*). Whether the import
  is SFW-only is a question for the owner (question a), not a build gate (ruling R5).
- A rewarded ad, interstitial or VIP gate appearing anywhere in these two tabs.
- A tab bar that truncates a label ("Wallpap…"), overflows at 360 dp wide with 1.3× text,
  or draws one label visibly smaller than its neighbours at 360 dp.
- A headline cut with "…" in the news list at 360 dp and normal text size.
- Content hidden under the status bar or the bottom nav.
- A failed refresh blanking a page that had content, an error that repeats on every
  scroll tick, or a list whose paging is dead until the app restarts.
- Either tab impossible to turn off without shipping a build.

## API (real shapes, base `https://mugenstream.fun`, all GET, no auth)

Both list endpoints change shape depending on whether `page` is sent: without it they
return a bare array. **The app always sends `page` and a fixed numeric `limit`.** A
non-numeric `limit` on the wallpaper list returns the whole catalogue in one response,
so `limit` is a compile-time constant, never user input.

### `GET /api/posts?limit=20&page=1`

```json
{"posts":[{"id":"8a8f6582-fd2c-4918-a061-2d7e05b82b9d",
  "title":"Frieren: Beyond Journey's End Manga Creators 'Plan' to Resume Serialization in 2027",
  "slug":"frieren-beyond-journey-s-end-manga-creators-plan-to-resume-serialization-in-2027-1i6i2e",
  "summary":"The January issue of Shogakukan's Shonen Sunday magazine reported on Wednesday…",
  "featuredImage":"https://www.animenewsnetwork.com/thumbnails/crop600x315gFH/encyc/A24449-2577738890.1732759356.jpg",
  "createdAt":"2026-12-03T03:52:02.340Z"}],
 "total":2494,"pages":125}
```

- Item keys are exactly `id, title, slug, summary, featuredImage, createdAt`. No author,
  no category.
- Default limit 20, capped at 50. Sorted `createdAt` descending. `createdAt` is the
  **ingest time in UTC**, not the source's publish time.
- A page past the end is HTTP 200 with `"posts":[]`.
- `featuredImage` is null on about 5% of posts; hosts are animenewsnetwork.com (69%),
  static.animecorner.me (25%), mugenstream.fun. There is no thumbnail field: the image
  is the source's own file. For the 20 newest posts they totalled 4.7 MB, with four
  static.animecorner.me files of 0.5–1.4 MB (up to 1920×1080).
- Titles are long: over the 50 newest, median 69 characters, p90 103, max 140.
- About 8–20 new posts arrive every ~3 hours, so page offsets drift: the app de-duplicates
  by `id`.

### `GET /api/posts/<slug>`

```json
{"id":"ae18852d-c100-47d7-81e3-e280fab010e8",
 "title":"[Photo Gallery] SPYAIR Rocked London in EUROPE TOUR 2026",
 "slug":"photo-gallery-spyair-rocked-london-in-europe-tour-2026-sdcj65",
 "summary":"November will be a month to remember for Gintama and Haikyu!! fans, as SPYAIR…",
 "content":"<p>November will be a month to remember…</p><p>As one of the early birds…</p><p><a href=\"https://animecorner.me/photo-gallery-spyair-rocked-london-in-europe-tour-2026/\">Read the full story</a></p>",
 "featuredImage":"https://static.animecorner.me/2026/12/1796240712-b4a23b05f673ea9a873330572fd92d5d.jpg",
 "featuredImageAlt":null,"createdAt":"2026-12-03T03:52:21.464Z"}
```

- Slug only: a UUID returns 404. Unknown slug: HTTP 404 `{"error":"Not found"}`.
- `content` is HTML. About 99% of posts are 1–4 `<p>` excerpts plus a final
  `<p><a href="…">Read the full story</a></p>`; that anchor is the **only** attribution
  the API gives. A few in-house posts (Aug 2026) are 6–7 KB with
  `h2, h3, ul/li, strong, em, hr`, a YouTube `<iframe>` and relative links
  `href="/news/<slug>"`. No `<img>`, `<script>` or tables were seen in 35 bodies.
- `summary` is usually the opening of `content`, but not always: on some posts the lede
  exists only in `summary` and the body starts mid-story.
- `mugenstream.fun/news/<slug>` and `/blog/<slug>` return 404: there is **no web page per
  article**, so there is nothing of ours to share a link to.

### `GET /api/wallpapers?limit=36&page=1[&type=IMAGE|VIDEO]`

```json
{"wallpapers":[
 {"id":"fed93eb9-4d5f-46c6-8643-cc20e043a0c3","title":"Anime scenery","description":null,
  "fileUrl":"https://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg","type":"IMAGE",
  "uploaderId":null,"downloadsCount":8,"sourceId":"wh_8gpwmy","posterUrl":null,
  "hlsUrl":null,"transcodeStatus":null,"transcodeError":null,"appliedCount":1,
  "createdAt":"2026-12-03T00:32:02.486Z","categories":[],"tags":[]},
 {"id":"a7758a1b-1bd8-4ab2-b2d3-7d5849736caa","title":"This may contain: a man standing on top of a tall building…",
  "description":null,
  "fileUrl":"https://v1.pinimg.com/videos/iht/expMp4/dc/75/45/dc754515afb703b0cceb5b530496c657_720w.mp4",
  "type":"VIDEO","uploaderId":"df89fed4-169e-414c-b945-4733abb72d0c","downloadsCount":3245,
  "sourceId":"617837642705325786",
  "posterUrl":"https://mugenstream.fun/uploads/wallpapers/a7758a1b-1bd8-4ab2-b2d3-7d5849736caa/poster.jpg",
  "hlsUrl":"https://mugenstream.fun/uploads/wallpapers/a7758a1b-1bd8-4ab2-b2d3-7d5849736caa/index.m3u8",
  "transcodeStatus":"ready","transcodeError":null,"appliedCount":46,
  "createdAt":"2026-08-07T06:06:53.145Z","categories":[],"tags":[]}],
 "total":793,"pages":23}
```

This is the shape **today**, and it is all the app needs. The model also reads two
optional fields, `thumbUrl` and `previewUrl`, in case the server ever sends them (*Server
follow-ups*). It does not send them today, and an item is valid without them (ruling R1).

- Default limit 18, capped at 60. `type` is case-sensitive: only `IMAGE` and `VIDEO`
  filter; anything else is silently ignored. 729 images, 64 videos.
- **Images:** 599 on `w.wallhaven.cc/full` (0.2–20.4 MB, up to 10335×4134, mostly
  landscape desktop art: 26 of 30 and 29 of 32 in two samples), 127 on `i.pinimg.com`
  (mostly portrait). 235 are PNG. The 60 newest items are all wallhaven images. The API has
  **no thumbnail field and no width/height** today.
- **Videos:** all `v1.pinimg.com` mp4 (0.24–11.4 MB, mostly portrait, 8–30 s; 32 H.264,
  26 HEVC, 6 AV1). Every one has a `posterUrl` (a JPEG, 34–80 KB) and a
  server-transcoded `hlsUrl` with `transcodeStatus: "ready"`, both on our own server.
  Most posters are portrait, not all: in the sample below 11 of 13 were portrait
  (360×640 to 720×1280) and 2 were landscape (720×406).
  10 of the 64 have a `fileUrl` that is a 240w or 360w Pinterest rendition, so the file
  Save stores is smaller than what the preview plays (Risks).
- **A second sample** (measured 2026-12-03, 108-item sample: list pages 1, 9 and 20,
  fetched with the user agent `Dart/3.6 (dart:io)`, the kind the app's own image
  requests go out with): 72 `w.wallhaven.cc` images (35 jpg, 37 png), 23 `i.pinimg.com`
  images, 13 `v1.pinimg.com` videos. `tags` and `categories` were empty on every item.
  What each host offers as a small file is in *Where a tile's picture comes from*.
- `sourceId` is `wh_<id>` for wallhaven and an all-digit pin id for Pinterest; at least
  one Pinterest image has a hex id, which gives no source link.
- A wallhaven import runs every 6 hours, so offsets drift: de-duplicate by `id`.
- **Counters:** the NooN code never called a counter endpoint and none exists (no public
  write route). `GET /api/wallpapers/<id>` adds 1 to `downloadsCount` as a side effect of
  being read, so the number counts detail opens, not downloads. **The app never calls the
  detail endpoint** (the preview is given the item from the grid) and shows no counts
  **(my call)**.

## Where a tile's picture comes from (no server change)

The first revision asked the server to store a thumbnail and a preview for every image
(P1 there). That is not happening for this release, and it is not needed: both image
hosts already publish a small file for every picture, and every video already has a
poster on our own server. Rulings R1, R2 and R3.

### What was measured

Measured 2026-12-03, 108-item sample (list pages 1, 9 and 20 of
`GET /api/wallpapers?limit=36`, user agent `Dart/3.6 (dart:io)`). The detail endpoint
was not called.

| Source | In the sample | The original (`fileUrl`) | The small file | What came back |
|---|---|---|---|---|
| wallhaven | 72 images (35 jpg, 37 png) | `https://w.wallhaven.cc/full/<xx>/wallhaven-<id>.<jpg or png>`; `sourceId` is `wh_<id>` | `https://th.wallhaven.cc/lg/<xx>/<id>.jpg`. Always `.jpg`, also for a png original. `<xx>` is the first two characters of `<id>`. | 200 for 72 of 72. Every one exactly 432×243, a fixed 16:9 crop. 1.69 MB for all 72 together, about 23 KB each. None slower than 3 s. |
| Pinterest image | 23 images | `https://i.pinimg.com/736x/<a>/<b>/<c>/<hash>.jpg`, which is already a 736-pixel-wide rendition | the same URL with its first path segment replaced by `474x` | 200 for 23 of 23. 474 px wide, in the picture's own shape: 20 of 23 portrait, around 9:16; 3 landscape. `originals/` answers 403, so the 736x file is the best file there is. |
| Pinterest video | 13 videos | `https://v1.pinimg.com/videos/…mp4` | `posterUrl`, on mugenstream.fun | 200 for 13 of 13, in 0.6–1.2 s. 11 portrait, 360×640 to 720×1280; 2 landscape, 720×406. |

`tags` and `categories` were empty on all 108 items.

### The tile URL (ruling R2)

One pure, unit-tested function, `wallpaperTileUrl`, decides which URL a tile loads. The
first rule that matches wins:

1. `thumbUrl`, when the server sent one and it is not empty. (It does not today.)
2. The item is a VIDEO → its `posterUrl`. With no poster there is no picture: the tile
   is the `surface` box with the Live badge.
3. `fileUrl` is on the host `w.wallhaven.cc` with the path
   `/full/<xx>/wallhaven-<id>.<ext>` → `https://th.wallhaven.cc/lg/<xx>/<id>.jpg`.
4. `fileUrl` is on the host `i.pinimg.com` → the same URL with its first path segment
   replaced by `474x`. A URL that is already `474x` comes back unchanged.
5. Anything else → `fileUrl` itself, decoded at slot size.

A malformed URL never throws. It falls through to rule 5, or, when `fileUrl` is empty or
is not an `http`/`https` URL, to "no picture". Rule 5 is a safety net for a host the app
has never seen: it downloads that one item's original for its tile, and its preview then
fetches the same file once more into the originals cache. It matched 0 of the 108
sampled items.

### The tile shape (ruling R3)

A second pure function, `wallpaperTileAspect`, gives a tile's width ÷ height: **16/9 when
rule 3 is the rule that matched** (the wallhaven thumbnail is a fixed 16:9 crop, so the
tile shows all of it), **9/16 with `BoxFit.cover` for everything else**. The grid is a
masonry, so the two shapes sit side by side (*Wallpapers grid*).

### Server follow-ups (none is a prerequisite)

- **F1. Stored renditions for image wallpapers** (the old P1): a thumbnail and a
  preview-sized file per image on our own server, returned as `thumbUrl` and
  `previewUrl`. It would take the app's image traffic off wallhaven and Pinterest and
  make a preview cost a few hundred kilobytes instead of an original. The app already
  reads both fields: rule 1 above and the preview use them the day they appear, with no
  new build. Whether to do it is question b.
- **F2.** A downloadable mp4 of the server's own transcode for videos (`downloadUrl`).
- **F3.** A small `thumbnail` for posts.

### Why not the on-demand resizer

The first draft loaded tiles from `GET /_next/image?url=<fileUrl>&w=384&q=75` and the
preview from `w=1920`, and called it verified. That only held for images the server had
already resized. Measured on 2026-12-03:

- Warm images (`X-Nextjs-Cache: HIT`) answer in about a second. Cold ones often do not
  answer at all: one at a time, `w=384` and `w=1920` requests for items on deep pages and
  for the newest item in the catalogue ended in an nginx 504 after 60 seconds.
- Of the 36 thumbnails of one grid page fetched six at a time, 15–20 answered within a
  second and the rest had sent nothing after 25–34 seconds. A re-check for this revision
  of two deep-page thumbnails sent nothing in 15 seconds each while a warm one took
  0.75 s.
- While cold requests were pending, a thumbnail that had been a HIT a minute earlier got
  no response in 20 seconds: cold work appears to starve warm requests. wallhaven itself
  served the same originals in 0.3 s, so the stall is in the resizer. Cause not found.
- The resizer bounds width and keeps the source's shape. `w=384` of a 16:9 original is
  384×216 (ultrawide: 384×160); `w=1920` is 1920×1080. The first draft's portrait tile
  (286×508 px) stretched that about 3.2×, and its fullscreen preview about 2.2–3×. PNG
  sources come back as PNG: 35–93 KB at `w=384`, 761 KB at `w=1920`.

So a page of 36 tiles would fire up to 36 cold full-size decodes at the server, most of
the newest tiles would be blank for a minute and then fail, and the ones that arrived
would be soft. The hosts' own thumbnails have none of these problems: they exist
already, none took longer than 3 seconds, and nothing is computed while a viewer waits.
**The app never calls `/_next/image`.**

## Remote switches

`ServerConfig` (`lib/app/model/server_config.dart`, read from `surajAnime/appConfig`)
gains two booleans, in the pattern `secureScreen` and `watchPartyEnabled` already use:

| Field | A missing field means | Why |
|---|---|---|
| `newsEnabled` | **on** | Setting `newsEnabled: false` answers a takedown complaint without a build. |
| `wallpapersEnabled` | **on** (ruling R5) | The owner asked for the tab, and nothing on the server has to happen first. Setting `wallpapersEnabled: false` turns it off for every installed build; `true`, or removing the field, turns it back on. It is the only brake on what the catalogue shows (Anti-goals, question a). |

- There is no build-time override. The first revision had a
  `--dart-define=FORCE_WALLPAPERS=true` for test builds; nothing needs forcing any more,
  so it is dropped (ruling R5).
- The set of tabs is read **once, when the shell is created**, from the cached config
  (startup is cache-first). A change in Firestore therefore shows from the next launch,
  or the one after if the background refresh had not finished. A first launch with no
  config has both tabs on.
- A tab that is off has no nav item, no page in the stack and no controller, and its
  links fall back to the website exactly as they do today.

## Screens

### The bar (up to five items)

```
┌──────────────────────────────────────────┐ 1 px AppColors.border on top, opaque
│   ⌂       ▤       ▦        ▧        ⚑    │ icon 24
│  Home   Manga    News  Wallpapers My List│ Mulish 12 (700 selected, 600 not)
│  ━━                                      │ 16×3 brand marker under the selected item
└──────────────────────────────────────────┘ 64 + bottom inset
```

| Tab | Label | Icon | Selected icon | Page |
|---|---|---|---|---|
| `HomeTab.home` | `Home` | `Icons.home_outlined` | `Icons.home_rounded` | `HiAnimeHomeView` |
| `HomeTab.manga` | `Manga` | `Icons.menu_book_outlined` | `Icons.menu_book_rounded` | `MangaHomeView(embedded: true)` |
| `HomeTab.news` | `News` | `Icons.article_outlined` | `Icons.article_rounded` | `NewsView(embedded: true)` |
| `HomeTab.wallpapers` | `Wallpapers` | `Icons.image_outlined` | `Icons.image_rounded` | `WallpapersView(embedded: true)` |
| `HomeTab.myList` | `My List` | `Icons.bookmark_border_rounded` | `Icons.bookmark_rounded` | `SmallAnimeListGridView` |
| (none) | | | | `SettingsView`, last in the stack, unreachable (Non-goals) |

- The bar and the page stack are built from the list of **enabled** tabs, in the order
  above. A tab's position is looked up in that list (`tabs.indexOf(tab)`); it is never
  the enum's own index, because with Wallpapers off My List is the fourth item, not the
  fifth.
- `Icons.image_*` rather than `Icons.wallpaper_*` **(my call)**: the wallpaper glyph is a
  line drawing in both variants, so selected and unselected would look the same.
- **Label widths, measured** from the advance widths in `assets/fonts/Mulish-Bold.ttf`
  (both weights resolve to Bold: only Regular and Bold are registered), at 12 px:
  Home 33.8, Manga 40.0, News 32.2, Wallpapers 66.8, My List 40.7 dp. At 1.3× text
  "Wallpapers" would be 86.8 dp. With five items a cell is 72 dp on a 360 dp phone and
  64 dp at 320.
- So **(my call)**: the label has **no side padding** (66.8 fits in 72), and all labels
  are drawn with text scaling **clamped to 1.0**
  (`MediaQuery.withClampedTextScaling(maxScaleFactor: 1.0)`), which is what Flutter's own
  `BottomNavigationBar` does. The five labels are then one size at every system text
  size. Because the label does not grow, each item has a tooltip with its label
  (long-press), and its semantics label is unchanged.
- Each label still sits in a `FittedBox(fit: BoxFit.scaleDown)` as a guard for 320 dp
  phones, where "Wallpapers" comes out about 4% smaller (11.5 px) than its neighbours.
  A label is never cut to "Wallpap…".
- One function, `homeDestinationOf(HomeTab)`, feeds both the bottom bar and the tablet
  rail; today they are two hand-copied lists.
- Manga, News and Wallpapers are built the first time they are shown (a small
  `LazyIndexedStack`), then kept alive. Home, My List and Settings are built at launch
  as today. Every page widget is created **once** and kept, as today's `_pages` field
  does, so switching tabs does not rebuild Home or My List.

### News list

```
┌────────────────────────────────┐
│ News                           │ PageAppBar, no back arrow (tab root)
│ ╭────────────────────────────╮ │ featured = the newest post
│ │        16:9 image          │ │ inset 16, radius 12, surface box if no image
│ ╰────────────────────────────╯ │
│ Frieren: Beyond Journey's End  │ Poppins 20/700, never cut
│ Manga Creators 'Plan' to       │
│ Resume Serialization in 2027   │
│ The January issue of Shogakuk… │ Mulish 14 textMuted, max 2 lines
│ 3 hours ago                    │ caption 12/600 textMuted
│ ────────────────────────────── │ 1 px border, inset 16
│ Daoko Releases New Album   ┌──┐│ title Mulish 15/600, wraps in full
│ "BIRTH IN BLUE" Including  │  ││ thumb 96×54 on a phone (112×63 on medium
│ Collaborations             └──┘│ and wider), radius 6; no thumb when the
│ 3 hours ago                    │ post has no image (text takes the width)
│ ────────────────────────────── │
│ …                              │
│            ◌                   │ loading more / "Couldn’t load more · Retry"
├────────────────────────────────┤
│        (the bar)               │ opaque nav; the list clears it + 16
└────────────────────────────────┘
```

- Featured card and rows are whole-area tap targets that open the article. No
  interstitial.
- **Headlines are the content of this list, so they are not cut.** Measured with the
  app's font file over the 50 newest titles at 360 dp: under the first draft's rule (3
  lines beside a 112 dp thumb, 204 dp of text) 21 of 50 row titles were cut at normal
  text size and 40 of 50 at 1.3×, and about 7 of 50 hero titles. Now the hero headline has no
  line limit, like the article page; a row headline wraps in full, with a guard of 8
  lines so a malformed title cannot fill the screen (no title today needs more than 6
  lines at normal size or 8 at 1.3×); and the thumb is 96×54 on a phone so the text
  gets 220 dp.
- Time is relative ("3 hours ago", via the existing `relativeTimeLabel`, which converts
  the UTC stamp to local) because `createdAt` is ingest time. A stamp that cannot be
  parsed shows nothing; it never falls back to "now".
- Pull to refresh is the plain `RefreshIndicator` the Manga tab uses, and it wraps
  **every** state, the empty and error states included; those two also have a `Retry`
  button. A tab that once got an empty answer is never stuck until the app restarts.
- Loading with nothing cached: a still skeleton (one 16:9 `surface` block, six row
  shapes), no shimmer.
- Images are the source's own `featuredImage`, decoded at slot size. That bounds memory,
  not data: see Risks.
- Tablets and the rail: the column is centred and capped at 720 dp.

### News article (`Routes.NEWS_DETAIL`, `/news-detail`)

```
┌────────────────────────────────┐
│ ← News                      ⤴  │ PageAppBar; action: Share
│ ╭────────────────────────────╮ │ 16:9 image, inset 16, radius 12
│ │           image            │ │ (left out when the post has none)
│ ╰────────────────────────────╯ │
│ [Photo Gallery] SPYAIR Rocked  │ Poppins 20/700, line height 1.3, never
│ London in EUROPE TOUR 2026     │ cut: the headline wraps in full
│ 3 hours ago · animecorner.me   │ MetaLine: age, source host
│                                │
│ November will be a month to    │ body: Mulish 16/500, line height 1.6
│ remember for Gintama and       │ (kit token kArticleBodyStyle)
│ Haikyu!! fans, as SPYAIR…      │ links: white, underlined
│                                │
│ [ ↗ Read the full story      ] │ SecondaryButton, full width
│ Source: animecorner.me         │ caption
└────────────────────────────────┘
```

- **Opened from the list:** the list hands its item to the page, so headline, image and
  summary are on screen at once; the summary is drawn in `textMuted` under the meta line
  while `GET /api/posts/<slug>` runs.
- **Opened without an item** (an in-app message link, or a `/news/<slug>` link inside
  another article): nothing is known until the request returns, which can take up to the
  client's 10 s connect and 15 s receive timeouts. The page shows the kit's spinner,
  centred under the app bar, not a blank page.
- **Share is disabled while there is no post** (still loading without an item, or failed
  without one).
- **The summary when the body arrives.** If the body starts with the summary's text (the
  usual excerpt), the body simply takes its place. If it does not (the lede exists only
  in `summary`), the summary **stays** as a standfirst in `textMuted` above the body, so
  the story does not start mid-thought.
- **The body is rendered natively** by our own small renderer on `package:html`, which
  is already in `pubspec.yaml` (see Approaches). The HTML is parsed into plain data
  (paragraph, heading, bullet, numbered item, quote, image, rule; spans with bold,
  italic, underline, link) and drawn with `Text.rich` in a builder list.
  - Handled: `p, div, section, h1–h6, ul, ol, li, blockquote, img, figure, hr, a, b,
    strong, i, em, u, br`, and loose text outside any tag.
  - Dropped entirely: `iframe, script, style, video, audio, object, embed, form, svg`.
    (In-house posts repeat the video as a normal link under the iframe.)
  - Anything unknown degrades to its text.
  - Links: `http`/`https` open in the browser through `openExternalUrl`;
    `/news/<slug>` (relative, or absolute on mugenstream.fun) opens that article in the
    app; every other scheme (`javascript:`, `data:`, `intent:`, …) is drawn as plain
    text with no tap.
  - Images inside a body: `http`/`https` only, 16:9, decoded at slot width.
- **Source.** When the body's last paragraph is a single link whose text is
  "Read the full story", it is taken out of the body and becomes the button and the
  `Source: <host>` caption (host without `www.`), and the host joins the meta line.
  In-house posts have no such link: no button, no caption.
- **Share** sends text, not a link to us (there is no page to link to):
  - with a source: `<title>` / `<source url>` / blank / `Shared from Suraj Anime` /
    `<Play Store url>`
  - without: `<title>` / blank / `Read it on Suraj Anime` / `<Play Store url>`
- Tablets: same 720 dp column.

### Wallpapers grid

```
┌────────────────────────────────┐
│ Wallpapers                     │ PageAppBar, no back arrow
│ (All) ( Images ) ( Live )      │ FilterPill row, filled; selected = white
│ ┌─────────────┐┌─────────────┐ │ 2 columns on a phone (3 from 600 dp,
│ │  16:9 tile  ││             │ │ 4 from 900 dp), gap 8, radius 6
│ └─────────────┘│  9:16 tile  │ │ wallhaven art: 16:9, shown whole
│ ┌─────────────┐│             │ │ everything else: 9:16, cover
│ │  16:9 tile  ││             │ │
│ └─────────────┘│ ▸ Live      │ │ live tiles: poster + "Live" badge
│ ┌─────────────┐└─────────────┘ │ each tile goes into the shorter column
│ │  16:9 tile  │┌─────────────┐ │ no titles, no counts
│ └─────────────┘│  16:9 tile  │ │
│            ◌   └─────────────┘ │
├────────────────────────────────┤
│        (the bar)               │
└────────────────────────────────┘
```

- **Layout (ruling R3).** A lazy masonry: **two columns on a phone, three columns from a
  window 600 dp wide, four from 900 dp**, 8 dp between tiles both ways, the page gutter
  at the sides. Each tile goes into whichever column is shorter at that point, so the
  columns stay level. It is `SliverMasonryGrid.count` from `flutter_staggered_grid_view`,
  which builds only the tiles near the viewport. The column counts are this grid's own:
  the poster grids' three, four and six columns would make a 16:9 tile 104 dp wide on a
  phone.
- **Shape (ruling R3).** A tile is **16:9 when its picture is a wallhaven thumbnail**
  (a fixed 16:9 crop, so all of it shows) and **9:16 with `BoxFit.cover` otherwise**
  (*The tile shape*). On a 360 dp phone every tile is 160 dp wide: 160×90 for wallhaven
  art, 160×284 for the rest. Landscape art, which is most of the catalogue, is shown
  whole and sharp from a file of about 23 KB instead of being cropped and upscaled into
  a portrait slot.
- **Which URL a tile loads:** the one `wallpaperTileUrl` returns (*The tile URL*),
  through `ContentImage`. Never the mp4, never a player, never `/_next/image`. A
  `fileUrl` reaches the grid only under rule 5 (a host the app does not know).
- **What a page costs in data.** The first page today is all wallhaven (the 60 newest
  items are): 36 thumbnails at about 23 KB each, about 0.85 MB (measured 2026-12-03,
  108-item sample: 1.69 MB for 72). A poster is 34–80 KB. The `474x` Pinterest files
  were not weighed.
- **How memory is bounded.** Every tile is decoded through `ResizeImage` at its slot's
  width in physical pixels, clamped to 160…480, and never above the file's own size
  (`ResizeImage` does not upscale). The largest a decoded tile can be:

  | Picture | Decoded at most | Memory |
  |---|---|---|
  | wallhaven thumbnail | 432×243 px | about 0.42 MB |
  | Pinterest `474x` file, at the usual 9:16 | 474×842 px | about 1.6 MB |
  | video poster (up to 720×1280 on the server) | 480×853 px | about 1.6 MB |

  On a 1080×2400 phone (393 dp wide at 2.75×; a tile is 176 dp, 485 px) the grid shows
  about 13 wallhaven tiles or 5 portrait ones at a time. With what Flutter keeps built
  just outside the viewport that is about 23 × 0.42 MB ≈ 10 MB, or about
  10 × 1.6 MB = 16 MB. Under 20 MB either way.
- **How sharp a tile is.** The thumbnails are 432 and 474 px wide, and that is all the
  hosts offer at this size. On a 1080-pixel-wide phone a tile is 480–488 px wide, so a
  wallhaven thumbnail is drawn at 1.11–1.13× and a Pinterest one at 1.01–1.03×. Denser
  screens and wide tablets enlarge them more (Risks).
- **What Flutter keeps, as opposed to what is on screen.** The app does not configure
  `imageCache`, so Flutter's defaults apply: decoded images stay cached after they
  scroll away, up to 100 MiB or 1000 entries, shared with every other screen. About 250
  wallhaven tiles or 65 portrait ones fill it. A long scroll of the grid therefore
  settles near that ceiling instead of at the on-screen figure, and then evicts oldest
  first. That ceiling is not changed here.
- **A tile whose image fails** shows a faint broken-image glyph (`textFaint`) on the
  `surface` box, so it cannot be mistaken for one still loading. It is tried again when
  the tile is built again (scrolled away and back) and when the grid is refreshed.
  Image requests time out after 15 seconds and run at most six at a time, which also
  keeps the app polite to the two hosts.
- **A video with no poster** is still listed: the `surface` box with the Live badge,
  tappable like any other tile. (Every video had a poster in the sample.)
- No title under tiles **(my call)**: the titles are filler or 120-character alt text.
- Filter: `All` (no `type`), `Images` (`type=IMAGE`), `Live` (`type=VIDEO`). Changing it
  drops the list, shows the skeleton and loads page 1 of the new filter; a response for
  the old filter that arrives late is ignored.
- Page size 36 (ruling R3: unchanged).
- Tiles the viewer has hidden are filtered out.
- Pull to refresh wraps every state, and the empty and error states have a `Retry`
  button, as in News.

### Wallpaper preview (`Routes.WALLPAPER_PREVIEW`, `/wallpaper-preview`)

```
┌────────────────────────────────┐ dark scrim behind the status bar
│ (←)                    (🔇)(⋮) │ 40 dp black-45% circles in 48 dp targets
│                                │
│        the wallpaper,          │ portrait window: BoxFit.cover, centred
│        edge to edge            │ tap the picture: buttons hide / come back
│                                │
│                                │
├━━━━━━━━━━━━━───────────────────┤ opaque panel; 2 dp brand line while the picture loads
│ Loading full quality… 42%      │ one caption line: progress, result or hint
│ [ ▦ Set as wallpaper         ] │ PrimaryButton (images, when supported)
│ [ ⭳ Save ]      [ ⤴ Share ]    │ SecondaryButtons
└────────────────────────────────┘
```

- **Top buttons.** Back, Mute (live) and More are 40 dp black-45% circles, each inside a
  **48×48 tap target** (the restyle asks for at least 44; the kit's app bar uses 48),
  with Mute and More at least 4 dp apart. It is one kit widget, `OverlayIconButton`, so
  the next full-bleed page does not redraw it.
- **Status bar.** The picture runs under it, so the page adds the same dark top scrim
  the kit's app bar uses and pins light status-bar icons. Hiding the buttons hides the
  top row and the panel only; the system bars stay.
- **Image shown (ruling R4).**
  1. **At once:** the tile's thumbnail (`wallpaperTileUrl`), which the grid has already
     downloaded.
  2. **Then the picture itself:** `previewUrl` if the server sent one, else `fileUrl`,
     which is the original for wallhaven and the 736x file for Pinterest. It is
     downloaded through the originals cache, with a 30-second limit to the first byte.
     While it downloads the panel shows a 2 dp progress line along its top edge and the
     caption `Loading full quality… 42%`.
  3. **Decoded at no more than 2400 px on its long side**, and never above the file's
     own size: a 16:9 original becomes 2400×1350 px, about 13 MB; a 736×1308 Pinterest
     file is about 3.9 MB; the worst case, a square, is 2400×2400 px, about 23 MB. One
     picture at a time.
- **Fit (ruling R4).** In a portrait window the picture is `BoxFit.cover`, centred: what
  it will look like as a wallpaper. In a window wider than it is tall (a tablet held
  sideways) it is `BoxFit.contain` on black, as before. Cover in a portrait window
  enlarges: a 16:9 picture decoded at 2400×1350 is drawn about 1.8× on a 1080×2400
  screen, and so is a 736×1308 Pinterest file. Android applies the same enlargement
  when the picture is set, so the preview is honest about it (Risks).
- **Thumbnail to picture.** The wallhaven thumbnail is a 16:9 crop. When the original is
  not 16:9, the picture can shift a little as the original takes the thumbnail's place.
- **One file for everything (ruling R4).** The file the preview downloaded sits in the
  originals cache, and Save, Share and Set take it from there: looking at a wallpaper
  and then saving it is one download, not two. If the download is still running when a
  button is tapped, the action waits for that same download and the caption changes to
  `Downloading… 42%`. If the server ever sends `previewUrl`, the preview loads that
  smaller file instead, and the original is fetched at the first Save, Set or Share.
- **Originals can be large.** 0.2–20.4 MB (the largest measured was 20.4 MB,
  10335×4134), about 6 MB on average. The first draft did not load them to look at for
  that reason; ruling R4 loads them, because there is no mid-sized file to load instead,
  and the cost is recorded under Risks.
- **When the picture fails** (no first byte in 30 seconds, a network error, or a file
  that will not decode) the thumbnail stays and the caption says
  `Couldn’t load the full picture.` with a `Retry` action beside it. Save, Set and Share
  stay enabled; each tries the download again itself.
- **The decoded picture is evicted from Flutter's image cache when the page closes.**
  Left alone, each preview would stay in the 100 MiB cache (a 16:9 picture is about
  13 MB there) and eight of them would push out the Home and Manga posters.
- **Live preview:** the poster first, then a muted, looping `video_player` on `hlsUrl`
  when `transcodeStatus` is `ready` (our own H.264 stream), else the mp4. One player,
  disposed with the page, paused while the app is in the background. If it cannot
  start, the poster stays and the panel says so; Save and Share still work. A live
  preview always carries one line explaining that it cannot be set from here (Copy).
  Nothing is downloaded for a live preview until `Save video` or `Share` is tapped.
- **Buttons.**
  - Image, device can set wallpapers: `Set as wallpaper` (primary, full width), then
    `Save` and `Share` side by side.
  - Image, cannot set: `Save` (primary) and `Share` side by side.
  - Live: `Save video` (primary) and `Share` side by side.
  - While one action runs the three are disabled and the running one shows the kit's
    spinner. `SecondaryButton` gets the `loading` flag `PrimaryButton` already has, so
    this is true for Share and for Save when it is a secondary button.
  - On a tablet the panel's content is centred and capped at 720 dp, like News.
- **Results are shown in the panel's caption line, not as a floating notice.**
  `AppNotice` is drawn at the bottom inset + 16, which on this page is on top of the
  Save / Share row for four seconds after every action. The caption shows, in order of
  priority: the download progress of a running action; the result of the last action
  (4 seconds); the picture's own loading progress; a picture that failed (with `Retry`)
  or a player that cannot start; the live hint.
- **Set as wallpaper (ruling R7)** opens a sheet: `Home screen`, `Lock screen`, `Both`.
  Its source is the originals-cache file: already there when the preview finished
  loading, otherwise fetched now with the percentage caption. The file is handed to
  Android's own `WallpaperManager` with a crop hint that is the centre slice matching
  the screen's shape, the same centre the preview shows. Done through a small method
  channel in `MainActivity` (see Approaches). Nothing on the server is waited for.
- **What happens to the app after a wallpaper is set is not assumed.** On Android 12 and
  later a wallpaper change re-themes the system and normally recreates running
  activities. An app cannot opt out through `configChanges` (the list at
  `AndroidManifest.xml:46` does not cover it), and `MainActivity` uses no cached
  engine, so a recreated activity restarts the Dart side at the splash. This was **not
  reproduced** (no device run was allowed while this was written); what is known is
  that NooN's shipped code sent the viewer to the launcher after setting
  (`goToHome: true`). So the flow works either way:
  1. Just before the channel call the app stores `{target, at}` under
     `wallpaper_set_pending_v1`.
  2. If the app is still running when the call returns, the marker is cleared and the
     caption shows the result.
  3. If the app was restarted, the shell finds the marker when it first appears. A
     marker under two minutes old is cleared, the Wallpapers tab is opened and the
     notice `Wallpaper set` is shown. An older one is cleared silently.
  4. The temp folder is emptied when the shell starts, because a process that dies in
     the middle of a Save or a Share skips the `finally` that deletes its copy. (Set
     makes no copy: the channel reads the originals-cache file.)
  The plan's Task 6 ends with a run on an API 31+ emulator that records which of the
  two paths real phones take.
- **Save** copies the originals-cache file into the gallery album `Suraj Anime` through
  `gal`, with its real extension (235 of the images are PNG; NooN forced `.jpg`). Videos
  use `Gal.putVideo` with the mp4.
- **Share** (ruling R9: unchanged) shares that file with the line
  `Wallpaper from Suraj Anime`, the source page when one is known (`Source: <url>`), and
  the Play link. The first draft left the source out, which made More → Open source page
  the only attribution.
- **More (⋮)** sheet: `Open source page` (subtitle `wallhaven.cc` or `pinterest.com`),
  `Hide this wallpaper`.
  - The source page is derived from `sourceId` **(my call)**: `wh_<id>` →
    `https://wallhaven.cc/w/<id>`; an all-digit id → `https://www.pinterest.com/pin/<id>/`
    (both patterns return 200 today). Any other id: the row is left out. This is the
    only attribution the data allows.
  - Hide stores the id on the device, removes the tile and closes the preview. Its
    notice has an **Undo** action. It is a local filter, not a report: there is no
    endpoint to report to.
- **The originals cache** is its own small disk cache (3 files, 1 day). It is what makes
  Save after looking, or Share after Set, cost no second download. With the largest
  original at 20.4 MB that is at most about 60 MB on disk.

## Copy (verbatim)

`Retry` is the one label for a button that tries again, as on Home, the reader and the manga screens.

| Where | Text |
|---|---|
| Nav labels | `Home` · `Manga` · `News` · `Wallpapers` · `My List` (News and Wallpapers only when switched on) |
| News app bar | `News` |
| News, first load failed | icon `wifi_off_rounded` · `Couldn’t load news` · `Check your connection and try again.` · button `Retry` |
| News, nothing published | icon `article_outlined` · `No news yet` · `New stories show up here as they are published.` · button `Retry` |
| News, refresh failed with a list showing | notice `Couldn’t refresh` / `Showing the news you already have.` |
| Any list, next page failed | `Couldn’t load more · Retry` (the kit footer: white text, not red) |
| Article app bar | `News`; action tooltip `Share` (disabled while there is no post) |
| Article, could not load | icon `wifi_off_rounded` · `Couldn’t load this article` · `Check your connection and try again.` · button `Retry` |
| Article, 404 | icon `article_outlined` · `This article is gone` · `It may have been removed. There is more in News.` · button `Go back` |
| Article source | button `Read the full story` · caption `Source: <host>` |
| Article link failed | the launcher's own notice, unchanged: `Could not open link` / `No app on this device could open that link.` |
| Share text, with source | `<title>\n<source url>\n\nShared from Suraj Anime\nhttps://play.google.com/store/apps/details?id=com.surajanime.watch` |
| Share text, no source | `<title>\n\nRead it on Suraj Anime\nhttps://play.google.com/store/apps/details?id=com.surajanime.watch` |
| Wallpapers app bar | `Wallpapers` |
| Filter pills | `All` · `Images` · `Live` |
| Live badge | `Live` |
| Wallpapers, first load failed | icon `wifi_off_rounded` · `Couldn’t load wallpapers` · `Check your connection and try again.` · button `Retry` |
| Wallpapers, empty (All, Images) | icon `image_outlined` · `No wallpapers yet` · `New wallpapers show up here as they are added.` · button `Retry` |
| Wallpapers, empty (Live) | icon `image_outlined` · `No live wallpapers yet` · `New wallpapers show up here as they are added.` · button `Retry` |
| Wallpapers, refresh failed with a grid showing | notice `Couldn’t refresh` / `Showing the wallpapers you already have.` |
| Preview tooltips | `Back` · `More` · `Mute` / `Unmute` |
| Preview buttons | `Set as wallpaper` · `Save` · `Save video` · `Share` |
| Caption, loading the picture (an image preview, nothing else running) | `Loading full quality… 42%` (`Loading full quality…` when the size is unknown) |
| Caption, downloading (Save, Set or Share waiting for the file) | `Downloading… 42%` (`Downloading…` when the size is unknown) |
| Caption, live hint (a live preview with nothing else to say) | `Live wallpapers can’t be set from here yet. Save the video and set it from your gallery.` |
| Caption, live preview cannot play | `Preview can’t play on this device. You can still save it.` |
| Caption, the picture failed to load | `Couldn’t load the full picture.` · action `Retry` |
| Set sheet | title `Set as wallpaper`; rows `Home screen` · `Lock screen` · `Both` |
| Caption, set done (app still open) | `Wallpaper set on your home screen.` · `Wallpaper set on your lock screen.` · `Wallpaper set on your home and lock screen.` |
| Set done, found after an app restart | notice `Wallpaper set` / `Home screen` · `Lock screen` · `Home and lock screen`, on the Wallpapers tab |
| Caption, set failed | `Couldn’t set wallpaper. Save it and set it from your gallery instead.` |
| Caption, saved | `Saved to gallery. Look in the Suraj Anime album.` |
| Caption, permission refused | `Photo access needed. Allow photo access in Settings to save wallpapers.` |
| Caption, download failed (Save, Set or Share) | `Couldn’t download. Check your connection and try again.` |
| Caption, gallery write failed | `Couldn’t save. Something went wrong. Try again.` |
| Caption, share sheet failed | `Couldn’t share. Something went wrong. Try again.` |
| Share text, source known | `Wallpaper from Suraj Anime\nSource: <source url>\nhttps://play.google.com/store/apps/details?id=com.surajanime.watch` |
| Share text, no source | `Wallpaper from Suraj Anime\nhttps://play.google.com/store/apps/details?id=com.surajanime.watch` |
| More sheet | `Open source page` (subtitle `wallhaven.cc` / `pinterest.com`) · `Hide this wallpaper` |
| Hidden | notice `Wallpaper hidden` / `You won’t see it on this device again.` · action `Undo` |

Empty and error states use the kit's `EmptyState`. Notices use `AppNotice`, which gains
an optional action for Undo.

## Data and caching

| What | Where | Rule |
|---|---|---|
| News page 1 (20 posts) | default GetStorage box, key `news_feed_cache_v1` | Painted before the network call. Rewritten after every successful non-empty page-1 load. A failed load leaves it and the screen alone. |
| Wallpapers page 1 of **All** (36 items) | default box, key `wallpapers_feed_cache_v1` | Same rule. `Images` and `Live` are not cached. |
| Hidden wallpaper ids | default box, key `wallpapers_hidden_v1` | A list of ids, newest last, capped at 500. Undo removes the id again. |
| Pending wallpaper set | default box, key `wallpaper_set_pending_v1` | `{target, at}`. Written just before the channel call; cleared when it returns, or by the shell at the next start. |
| Later pages | memory only | De-duplicated by `id`. `hasNext` is `page < pages` and the page was not empty. Until a first load succeeds there is no next page: a list painted from the cache alone does not page. |
| Article bodies | not cached | The list item paints the top of the page; nginx caches the API. |
| News images | a dedicated `CacheManager` (`surajNewsImages`, 200 files, 14 days) | **(my call)** Kept apart from the default image cache, which holds 200 files and is where anime posters and manga covers live. |
| Wallpaper thumbnails and posters | a dedicated `CacheManager` (`surajWallpaperImages`, 400 files, 14 days) | Kept apart from news so a slow news host cannot hold up wallpaper tiles, and the other way round. |
| Both of the above | one file service | 15 s timeout to the first byte, at most 6 fetches at a time per manager. `flutter_cache_manager` has no timeout of its own and allows 10. |
| Wallpaper originals | a dedicated `CacheManager` (`surajWallpaperOriginals`, 3 files, 1 day) | Filled when an image preview is opened, and by Save / Set / Share when the file is not there yet. All four read the same file, so a wallpaper is downloaded once. 30 s timeout to the first byte, at most 2 fetches at a time, so a download that never starts ends in the failed caption instead of a spinner for good. |
| Temp copies for the gallery and share | `getTemporaryDirectory()/wallpapers/` | A copy of the cache file under its real extension. Deleted when the action ends; the folder is also emptied when the shell starts. Set makes no copy. |
| Decoded images in memory | Flutter's `imageCache`, defaults (100 MiB, 1000 entries) | Not changed. The preview's decoded image is evicted when the preview closes. |

One generic piece, `PagedFeed<T>`, carries the cache-first, refresh, load-more,
de-duplicate and stale-response rules for both tabs. It is the Manga home pattern
(`_paintCachedHome`, then refresh; a generation counter so a late response from before a
refresh or a filter change is dropped) written once. One rule the first draft missed: a
refresh **releases the load-more flag when it starts**, because a load-more that was in
flight is dropped as stale and would otherwise leave the footer spinning and paging dead
after a refresh that fails.

The API client is a new, small `MugenContentApi` with an injectable `Dio` **(my call)**,
not methods on `MugenApiService`: that service is an eagerly created `GetxService` with
a private `Dio` and no seam, and it also owns FCM token registration, which a fake would
have to stub.

## Approaches considered

**Overall**

- **A. Restore the last-shipped NooN modules from git (`653a5da^`) and recolour them.**
  Fastest to something on screen. Rejected: the grid loads originals, each live tile owns
  a player, the detail fetch inflates `downloadsCount`, every action is ad-gated, the
  controllers have the stale-filter and repeating-error bugs, and all of it is in the
  glass style the restyle deleted. More would be rewritten than kept.
- **B. Rebuild on the restyle kit, with one shared paged feed, a native article
  renderer, the image hosts' own thumbnails in a masonry grid and Android's own
  wallpaper API. (picked)**
- **C. Two thin webview tabs on mugenstream.fun.** Rejected: `/news` cards link straight
  out to the source sites and article pages return 404, a webview cannot save or set a
  wallpaper, nothing works offline, and it runs remote script inside the app.

**Article body**

- `flutter_widget_from_html` / `flutter_html`: a new dependency and its tree, for bodies
  that are almost always three paragraphs and a link. Not justified.
- Webview with the HTML injected (the legacy blog module's way): executes the remote
  iframe and inline styles, and its fixed-height trick clips long posts.
- **Own renderer on `package:html` (picked):** no new dependency (`html ^0.15.6`,
  `url_launcher`, `cached_network_image` are already there), nothing remote runs, and the
  parser is a pure function that is easy to test. The last-shipped `article_html.dart`
  proves the approach; it is rewritten rather than copied because it is built on the
  removed Kinetic theme, paints links red, and builds a non-lazy column.

**Wallpaper thumbnails**

- `fileUrl` with `memCacheWidth`: bounds the decode but still downloads up to 20 MB per
  tile, about 120 MB per page.
- Our own `/_next/image` resizer, on demand (picked in the first draft, **rejected after
  measuring**): cold images time out at 60 seconds, cold work starves warm requests, and
  the output keeps the landscape shape, so tiles and previews would be stretched 2–3×
  (*Why not the on-demand resizer*). Pre-warming it at import would fix the timeouts but
  not the shape, and its cache expires after 31 days.
- Files stored by the server at import (picked in the first revision as P1, **now a
  follow-up**): a thumbnail and a preview per image, served as static files next to the
  video posters. Still the cleanest answer, and still what F1 describes. But the server
  will not be changed for this release, and a tab that waits for it is a tab the owner
  does not get.
- **The hosts' own thumbnails (picked, ruling R2):** wallhaven's `lg` file (432×243),
  Pinterest's `474x` rendition, the stored poster for a video. Measured 2026-12-03,
  108-item sample: 108 of 108 answered 200. No server change, nothing computed while a
  viewer waits, about 23 KB for a wallhaven tile. The first revision rejected
  wallhaven's thumbnails as "300×200 landscape crops, too coarse for a portrait tile,
  and no help for Pinterest items". That size does not match the `lg` file measured
  here (432×243), and each objection is answered: the tile now has the thumbnail's
  shape, 432 px is enough for a two-column tile, and Pinterest has a rendition of its
  own. The costs: every phone talks to wallhaven and Pinterest
  directly (Risks), and there is no mid-sized file for the preview, so the preview
  loads the picture itself.

**Wallpaper grid layout**

- A uniform grid of portrait tiles with the wallhaven thumbnail cover-cropped into each:
  a 243-pixel-tall file filling a slot about 860 px tall is enlarged about 3.5×, and
  two thirds of every landscape picture is cut away.
- A uniform grid of 16:9 tiles: right for wallhaven, wrong for the Pinterest images and
  the live wallpapers, which are portrait.
- **A masonry of two tile shapes (picked, ruling R3):** each picture gets a tile of its
  thumbnail's shape. `flutter_staggered_grid_view` supplies the lazy sliver; it is pure
  Dart. If it does not resolve against this project, the plan's Task 4 has a
  hand-written packer to fall back on.

**Set as wallpaper**

- `async_wallpaper ^3.7.0` (what NooN used at 3.1.0): maintained, but not small. Its
  manifest adds `RECEIVE_BOOT_COMPLETED`, an exported boot receiver, two exported
  `WallpaperService`s and WorkManager; 3.2.0 did not compile against this project; it
  brings its own Kotlin Gradle setup into a build that is already pinned around KGP/AGP
  (`docs/superpowers/kgp-migration.md`); and it downloads the original itself with no
  progress and no crop.
- Leave it out and tell people to use the gallery: a wallpaper tab that cannot set a
  wallpaper misses its point.
- **A method channel in `MainActivity` calling `WallpaperManager.setStream` (picked,
  my call):** about 70 lines of Kotlin beside the two channels already there, one normal
  permission, no new Gradle plugin, and it lets us pass the centre crop so the result
  matches the preview. Images only. If a device reports wallpapers as unsupported or
  not allowed, the button is not shown and Save takes its place. The Kotlin cannot be
  unit-tested, so the task that adds it ends with one debug build and a run on an
  emulator; the Dart side is tested against a mocked channel.
- After setting, three ways to treat the app were weighed: assume it stays open (the
  first draft; unsafe on Android 12+), send the viewer to the launcher on purpose as
  NooN did (loses the place for nothing on phones that would have kept the app), or
  **store a marker and confirm on whichever side of a restart the app ends up (picked)**.

## The legacy blog module: delete

`lib/app/modules/blog/**` and `lib/app/data/services/blog_api_service.dart` are deleted
**(my call)**. Nothing can reach them (`Routes.BLOG_LIST`/`BLOG_DETAIL` have no `GetPage`,
`BlogBinding` is never created), they read a different, NooN-branded corpus from
`noonanime.com/api.php`, and they are broken against that API today (the detail parser
expects an envelope the server no longer sends; paging stops after page 1; the cache
never expires). Keeping them means two "news" implementations, one dead. Removed with
them: the `BLOG_LIST`, `BLOG_DETAIL` and `POST_DETAIL` route constants, and the manifest
intent filter that claims `https://noonanime.com/blog` links for this app (NooN's domain;
nothing handles the link once it arrives).

In-app message buttons get their native targets back: `mugenanime://news/<slug>` opens
the article, `mugenanime://news` and `mugenanime://wallpapers` (or `wallpaper/<id>`)
switch to the tab. Today all of them open a 404 on the website, and they keep doing
exactly that for a tab that is switched off.

## Risks accepted

- **Third-party hosting, now for tiles too (ruling R9).** Tiles and previews are fetched
  from wallhaven.cc and pinimg.com directly, by every phone; most news images come from
  ANN and Anime Corner. If wallhaven or Pinterest blocks the app, tiles from that source
  show the failed state and are retried by pull to refresh, previews of them show
  `Couldn’t load the full picture.` with Retry, and the rest keep working (video
  posters and the live previews are on our own server). Nothing crashes. A
  server-stored rendition (the old P1, follow-up F1) is the long-term fix; it is
  recorded as a follow-up, not a prerequisite.
- **A preview costs an original (ruling R4).** Opening the preview of a wallhaven image
  downloads its original: about 6 MB on average, 20.4 MB for the largest measured. Ten
  previews are about 60 MB of mobile data. A Pinterest preview downloads the 736x file,
  which is far smaller. The download is not cancelled when the viewer leaves the
  preview; the file finishes into the cache. `previewUrl` (F1) would remove this cost.
- **Very large originals may strain memory while they are decoded.** The decoded picture
  is capped at 2400 px, but a PNG has to be unpacked at its full size before it is
  scaled down: for the largest measured original (10335×4134) that is about 170 MB for
  a moment. This is reasoned from how Flutter decodes images, not measured on a device
  (a JPEG is scaled while it is read and does not have this problem; 37 of the 72
  sampled wallhaven originals were png). The plan's Task 9 watches memory while previews
  open. If it turns out to be a real problem, the fix is to read the picture's size
  from the file header first and keep the thumbnail for the largest ones.
- **Softness on dense screens and wide tablets.** The thumbnails are 432 and 474 px
  wide. On a 1080-pixel-wide phone a tile is about 485 px wide and they are drawn at
  1.02–1.13×. On a 1440-pixel-wide phone the tile is about 650 px wide and they are
  drawn at about 1.4–1.5×; on a 1280 dp tablet with four columns, about 1.3–1.4×. There
  is no larger thumbnail to ask for.
- **Landscape pictures the app cannot recognise.** Only a wallhaven item is known to
  have a landscape thumbnail. In the sample 3 of the 23 Pinterest images and 2 of the
  13 video posters were landscape too (5 of 108 items). The API has no width or height,
  so they get a 9:16 tile like their neighbours and are centre-cropped and enlarged
  about 3× there.
- **Portrait pictures on wallhaven** get a 16:9 tile all the same, because their
  thumbnail is a 16:9 crop of them. The preview shows the whole picture.
- **Landscape art as a phone wallpaper.** Most wallhaven items are desktop-shaped. The
  grid shows them whole, but the preview in a portrait window and the wallpaper that
  gets set are the centre slice, enlarged (about 1.8× for 16:9 art on a 1080×2400
  screen; 2.2× when the original is only 1920×1080). Letting the viewer drag to choose
  the crop is left for later.
- **Third-party text and art on Play.** News bodies are excerpts with the source link
  kept prominent, and some carry scrape artefacts (`Shogakukan 's`). Wallpapers carry no
  licence and many are named-artist works. This is what NooN shipped. The answer here
  is the two remote switches and the source in the share text; see question a.
- **News images cost data.** A news row downloads the source's own image, up to 1.4 MB
  for a 96×54 dp thumbnail; the first view of a 20-post page is about 5 MB, then it is
  on disk for 14 days. Accepted until the server stores a post thumbnail (follow-up
  F3).
- **Low-resolution live clips.** For 10 of the 64 videos the only downloadable file is a
  240w or 360w Pinterest rendition, so Save video stores a clip coarser than the HLS
  preview. Accepted until the server offers its own mp4 (follow-up F2). The API does
  not say which items these are, so they are not labelled.
- **The app may restart after a wallpaper is set** (Android 12+). The viewer then lands
  on the Wallpapers tab with the confirmation, not on the preview they were looking at.
- **HEVC/AV1 saved videos** may not play on some phones. The API does not say which
  codec a clip uses.
- **Hide cannot be reviewed.** After the Undo notice goes, a hidden wallpaper stays
  hidden on that device; after 500 hides the oldest come back.
- **Nav labels do not grow with the system text size** (they are clamped so five fit at
  one size). The tooltip and the screen-reader label carry the name.
- **Titles are not shown** for wallpapers, so the grid has no text to describe a tile to
  a screen reader beyond "Wallpaper" / "Live wallpaper".
- **One more package.** `flutter_staggered_grid_view` is a third-party package, pure
  Dart, used by one screen.

## Left to the builder

- Skeleton shapes and fade durations.
- Whether `PagedFeed` is a plain class or a `GetxController`; the behaviour in the plan's
  tests is what is fixed.
- The exact Kotlin threading (a plain thread or an executor), as long as the stream copy
  is off the main thread and the result is posted back on it.
- Whether the progress caption needs throttling.
- Whether the news hero image keeps a `Hero` animation into the article (welcome if it
  is free; tags must be the post `id`, not the slug).
- The look of the wallpaper skeleton beyond "the grid's two shapes, in `surface`".

## Open questions for the owner

Two things are still open. Neither blocks the build or the release.

a. **Is the wallhaven and Pinterest import SFW-only?** The app cannot check, and it
   cannot filter: the API carries no rating, no tags and no categories. The tab ships
   switched on (ruling R5), so until this is answered the remote switch
   `wallpapersEnabled: false` is the only brake.
b. **Should the server store its own thumbnail and preview for each image later**
   (follow-up F1, the old P1)? It would end the dependence on wallhaven and Pinterest
   answering every phone directly, and make a preview cost a few hundred kilobytes
   instead of an original. The app already reads `thumbUrl` and `previewUrl`, so
   nothing in it would have to change.

Answered by the second revision's rulings, and no longer open: who makes the server
change and when (nobody, for this release: R1); whether Wallpapers is off until a
Firestore field turns it on (no, it is on unless the field says `false`: R5); whether
news or wallpaper pushes come back (no: R8).

## Orchestrator rulings 2026-12-03 (second revision)

Binding on this spec and on the plan. Each ruling is listed with the measurement that
backs it. "The sample" is the one measured 2026-12-03: 108 items from list pages 1, 9
and 20, fetched with the user agent `Dart/3.6 (dart:io)`.

- **R1. No server prerequisite.** `thumbUrl` and `previewUrl` are optional fields the
  model reads if the server ever sends them; a wallpaper is valid without them.
  Backing: all 108 items in the sample had a small file that could be fetched without
  them.
- **R2. The tile URL is one pure function, `wallpaperTileUrl`:** `thumbUrl`; a video's
  `posterUrl`; wallhaven's `th.wallhaven.cc/lg/<xx>/<id>.jpg`; Pinterest's `474x`
  rendition; else `fileUrl` itself. First match wins; a malformed URL never throws.
  Backing: 72 of 72 wallhaven thumbnails, 23 of 23 `474x` files and 13 of 13 posters
  answered 200.
- **R3. Tile shape and grid.** `wallpaperTileAspect` is 16/9 for a wallhaven thumbnail,
  else 9/16 with cover; a lazy masonry of two columns, three from 600 dp and four from
  900 dp, 8 dp gaps, from `flutter_staggered_grid_view`; a tile is decoded at its slot
  width, clamped to 160–480 px; page size stays 36. Backing: every wallhaven thumbnail
  was exactly 432×243 (about 23 KB; 0.42 MB decoded); the `474x` files were 474 px
  wide, 20 of 23 portrait.
- **R4. The preview** shows the tile's thumbnail at once, then `previewUrl` if there is
  one, else `fileUrl`, through the originals cache, with visible progress and a 30 s
  first-byte limit, decoded at no more than 2400 px on the long side. Save, Share and
  Set use that same cache file. If the picture fails the thumbnail stays, with Retry.
  Cover in a portrait window, contain on black in a landscape one. Backing: a Pinterest
  `fileUrl` is already the 736x file and `originals/` answers 403, so there is nothing
  better to load; one wallhaven original measured 20.4 MB (first probe), which is why
  the cost is written down.
- **R5. `wallpapersEnabled` is on when the Firestore field is missing;**
  `wallpapersEnabled: false` turns the tab off remotely; `newsEnabled` is unchanged
  (missing = on); `FORCE_WALLPAPERS` is dropped. SFW is a question for the owner, not a
  build gate. Backing: `tags` and `categories` were empty on 108 of 108 items, so there
  is nothing for the app to filter on and the switch is the only brake.
- **R6. No lock directory for Flutter commands and no filtered analyze baseline.** The
  plan runs alone, one implementer at a time, after the Hindi player work is committed.
  Never two Flutter, Dart or Gradle commands at once; `flutter analyze` at or below 119
  issues over the whole project; the full suite in two halves. Backing: a scheduling
  decision, not a measurement.
- **R7. Set as wallpaper waits on nothing server-side.** Its design is kept (method
  channel, pending marker, a debug build before the commit); its source file is the
  originals-cache file from R4. Backing: as R4.
- **R8. Push notifications for news and wallpapers stay off.** Every commit of the plan
  ends with the trailer `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
  Backing: a decision; about 8–20 posts arrive every 3 hours (first probe).
- **R9. Attribution and share for wallpapers are unchanged** (the source link comes
  from `sourceId`). Hot-linking is written down as a risk, and a server-stored
  rendition is a follow-up (F1), not a prerequisite. Backing: all 95 image tiles in the
  sample are served by wallhaven (72) or Pinterest (23).

## Revision notes (2026-12-03, first revision)

What the critique found, what was re-checked, and what changed. These are the first
revision's notes, kept as history. Four of them were overtaken by the second revision
and say so in italics; the rulings above are what holds.

- **Thumbnails.** Re-checked by curl: two cold deep-page thumbnails sent nothing in 15 s,
  a warm one took 0.75 s and was 384×216. → No `/_next/image` in the app, a visible
  failed state with retry, a fetch timeout and a concurrency cap, separate disk caches
  for news and wallpapers. The "Verified" sentence and the KB figures of the first draft
  are gone. *The first revision also asked the server for stored renditions (P1). The
  second revision uses the hosts' own thumbnails instead (rulings R1, R2); the old P1 is
  follow-up F1.*
- **Blurry cover-fit.** Same measurement. → Decode bounds and the memory figures redone;
  a landscape window uses contain. *The first revision's answer was portrait-cropped
  renditions from the server. The second's is a tile in the thumbnail's own shape
  (ruling R3) and the picture itself in the preview (R4), with the figures redone
  again.*
- **App restart after Set as wallpaper.** Checked in the repo (manifest `configChanges`,
  no cached engine, NooN's `goToHome: true`); not run on a device. → Pending marker,
  confirmation on either side of a restart, temp folder emptied at start, a device probe
  at the end of the task that adds the Kotlin.
- **Paging could die after a failed refresh.** Read off the first draft's own state
  machine. → Refresh releases the load-more flag; initial paging state stated.
- **Shared worktree.** `git status` showed the other plan's uncommitted files. → A fake
  video platform of this plan's own and rules for working beside the other plan. *All of
  that is gone (ruling R6): the plan now runs alone, after the other plan is committed,
  with no lock and no filtered baseline, and its tests use the shared fake.*
- **No way to turn a tab off.** → `newsEnabled`, `wallpapersEnabled`, tabs built at run
  time, source URL in the wallpaper share text. *The first revision also kept Wallpapers
  off by default and made SFW a release gate. The second turned the tab on by default
  and made SFW a question for the owner (ruling R5).*
- **Cut headlines.** Re-measured: 21 of 50 row titles cut at 3 lines, 40 of 50 at 1.3×.
  → No cap on the hero, rows wrap in full, smaller thumb on phones.
- **Nav label.** Re-measured: "Wallpapers" is 66.8 dp, not 61. → No side padding, text
  scaling clamped for all five labels, figures corrected.
- **"Live" promised a Set button.** → The label stays; a live preview always says why
  there is no Set button.
- **Kit gaps.** `SecondaryButton` had no `loading`; overlay buttons were 40 dp targets;
  `PagedFooter` was red and lived in the manga module; a second badge look. → All four
  go into the kit.
- **Smaller fixes.** Seedless article loading state; summary kept as a standfirst;
  refresh and Retry on empty states; Undo for Hide; results in the preview's caption
  line; status-bar scrim; 720 dp cap on the panel; preview evicted from the image cache;
  copy for link, save and share failures; corrected API figures (20.4 MB originals,
  poster sizes, low-resolution live clips); originals cache cut to 3 files.
- **Order of work.** The shell is built before Set as wallpaper so the screens can be
  looked at on a device mid-way; the Kotlin is compiled in the task that adds it; the
  blog removal and the link change are separate commits. (Plan.)
