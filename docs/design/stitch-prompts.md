# Suraj Anime — prompts for Google Stitch

Paste block 1 first, then the others one at a time in the same Stitch project.
Stitch gives better results with a few screens per generation.

If a screen comes back too busy, follow up with:
"Simplify this screen: fewer elements above the fold, more spacing, keep only one primary button."

## 1. Style, splash, onboarding and sign-in

```
Design a mobile app (Android, 390 x 844) called "Suraj Anime": a streaming app for
anime in Sub, Dub and Hindi, plus manga, anime news and wallpapers. Audience: young
anime fans in India and Nepal on mid-range phones.

Style: calm, cinematic, dark. It should feel like a premium streaming app, natural
and uncluttered, not flashy or gamer-like.
- Background #0A0A0A, cards #161616, sheets #1F1F1F, hairlines #2A2A2A.
- Text #F5F5F5, secondary #A3A3A3, hints #6B6B6B.
- One accent only: red #E50914, used sparingly (logo, progress bars, selected tab
  marker). Primary buttons are solid white with black text; secondary buttons are
  white at 20% opacity.
- Titles in Poppins SemiBold, body in Mulish. Solid colour text only: no gradient
  text, no neon glows, no glassmorphism, no heavy shadows.
- 16 px page margins, 12 px card radius, 6 px poster radius, generous spacing.
- Artwork is the hero: large anime posters and key art, UI stays quiet around it.
- Logo: a rising sun mark with the letter S.

Screens:
1. Splash: black screen, the sun mark rising over a thin horizon line in the
   centre, "Suraj Anime" wordmark below, a thin red loading line at the bottom.
2. Onboarding, 3 slides: full-bleed anime key art fading to black at the bottom,
   one short headline and one line of body text, page dots, "Skip" top right, a
   white "Next" button; the last slide says "Get started".
3. Sign in: small logo, heading "Welcome back", a full-width "Continue with Google"
   button with the Google logo and label, a divider "or", Email and Password fields
   with labels above them, "Forgot password?" link, a white "Sign in" button, and
   "New here? Create an account" at the bottom.
4. Create account: same layout with Name, Email, Password and a "Create account"
   button.
```

## 2. Home and browsing

```
Same app and style. Design these screens:
1. Home: header with the logo and wordmark on the left, search and notification
   icons on the right. A row of filter pills: All, Sub/Dub, Hindi, Categories. A
   large billboard of the featured anime (key art, title, genres, a white "Play"
   button and a "My List" button, small language badge). Then horizontal rows:
   "Continue watching" (landscape cards with a red progress bar and episode
   number), "Top 10 this week" (posters with big rank numbers), "Recently updated",
   "Recently added", "Movies". Posters carry a small "Hindi" or "Sub/Dub" badge.
   Bottom navigation with icon and label: Home, Manga, News, Wallpapers, My List;
   the selected tab has a small red marker.
2. Search: search field, recent searches as a list, genre chips, results as a
   3-column poster grid with the same All / Sub/Dub / Hindi pills.
3. Categories / filter: genre, type, year and status filters as chips, with an
   "Apply" button.
4. View all: a titled 3-column poster grid with the language pills.
5. Release schedule: day tabs across the top and a list of anime airing that day
   with time, poster, title and episode number.
```

## 3. Detail and player

```
Same app and style. Design these screens:
1. Anime detail: key art at the top fading into the page, title, year, rating,
   episode count and genres on one quiet line, a white "Play" button, then icon
   actions (My List, Download, Share, Watch party). A collapsible synopsis, a
   Sub / Dub / Hindi language switch, a season selector, an episode list (thumbnail,
   number, title, watched progress, download icon), then "More like this" posters,
   then comments and a star rating.
2. Watch page (portrait): video player on top, below it a "Now playing" block with
   title and episode, server pills, an action card (Next episode, Download,
   Report), the episode list and comments.
3. Player (landscape, fullscreen): top bar with back, title and settings; centre
   rewind 10 / play / forward 10; bottom scrubber with intro and outro marks, time,
   a "Skip intro" pill, subtitles, quality, speed, lock and next-episode buttons.
4. Player settings sheet: Quality, Subtitles, Audio, Speed and Server as rows.
```

## 4. Library, manga, news and wallpapers

```
Same app and style. Design these screens:
1. My List: poster grid of saved anime with a real empty state ("Nothing saved yet").
2. Downloads: list of downloaded episodes grouped by anime, with size, progress and
   a storage summary.
3. Watch history: list rows with thumbnail, title, episode and a progress bar.
4. Manga home: featured manga billboard, rows for "Continue reading", "Popular",
   "Latest updates", with portrait covers.
5. Manga detail: cover, title, author, status and genres, a white "Read" button,
   synopsis, chapter list with read marks and download icons.
6. Manga reader: full-screen page, a thin top bar and a bottom bar with a page
   slider, chapter navigation, reading mode and brightness, shown only on tap.
7. News: one large featured story (image, headline, summary, time) and below it
   rows with headline, time and a small thumbnail.
8. News article: image, headline, date and source, standfirst, comfortable body
   text, a "Read the full story" button and a share icon.
9. Wallpapers: pills All / Images / Live and a 2-column masonry grid of wallpapers;
   live ones carry a small play badge.
10. Wallpaper preview: the picture full screen, round back and more buttons on top,
    and a bottom panel with a white "Set as wallpaper" button, then "Save" and
    "Share".
```

## 5. Social, account and settings

```
Same app and style. Design these screens:
1. Watch parties: list of open rooms (anime poster, episode, host, number of
   viewers) and a "Start a party" button.
2. Party room: video on top, viewer avatars, live chat below with a message field.
3. VIP: benefits list (no ads, downloads, early access), plan cards with prices,
   one white "Go VIP" button. Classy, not pushy; gold #FFC107 only as a small accent.
4. Notifications: list of new-episode and comment-reply notices with a thumbnail,
   text and time; unread items have a small red dot.
5. Settings: profile header with avatar and name, then grouped rows: Account,
   Playback, Downloads, Notifications, Appearance, About, Sign out.
6. States: an empty state, a loading state (plain grey placeholders, no shimmer)
   and an error state with a "Retry" button, shown on the Home screen.
```
