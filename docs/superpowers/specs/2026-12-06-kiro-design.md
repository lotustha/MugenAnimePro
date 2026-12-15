# Kiro: new look and new name — design

Date: 2026-12-06. Branch `feat/kiro-design`, cut from `feat/unified-home`, worktree `D:\surajanime-home`.

## Intent

The owner finds the current sign-in screen and Home "unnatural". They designed a new
interface in Google Stitch and want the app to look like it, and to carry the design's
name, **Kiro**.

The design source is committed with this spec: `docs/design/kiro-stitch/`
(29 screens, one `code.html` each, and `kiro_design_system.md`). It is binding for
colour, type, spacing, shape, copy tone and the layout of each screen. Where this
document and the export disagree, this document wins; where this document is silent,
the export wins.

## Goals

1. The app is called Kiro wherever a user reads its name.
2. Every screen uses the Kiro design system: charcoal surfaces, off-white primary
   actions, one blue accent, Poppins titles and Mulish body.
3. Splash, onboarding, sign-in and create-account are rebuilt to the export.
4. The other screens are brought in line with their export screen.

## Non-goals

- No new features. The export draws things the app does not have: a Trailer button,
  picture-in-picture, saving a news article, a party join code, "Mark all read",
  a device-storage meter, a filter "Reset", fixed ₹ prices, named servers
  ("Mumbai 1"). None of these is built. A control the export shows for a feature that
  does not exist is left out, not drawn dead.
- No light theme.
- No change to what any screen does, to navigation, or to data.

## Anti-goals (these would make the work a failure)

- Changing the application id `com.surajanime.watch`, the Dart package name
  `suraj_anime`, the Firebase project, the Firestore document `surajAnime/appConfig`,
  FCM topics, `MugenApiService.appSlug` (`suraj-anime`), GetStorage keys, the
  keystore, or the Play Store URL. The rename is of the displayed name only. A
  renamed id would be a different app on Play and would cut users off from their
  purchases and data.
- Breaking sign-in, Google sign-in, billing or playback while restyling them.
- VIP prices written into the app. They keep coming from Play billing.

## Approaches considered

1. **Tokens first, then screens (chosen).** Switch the colour and type tokens and the
   shared kit to Kiro, sweep the hard-coded colours, rename, and draw the logo; the
   whole app changes look in one step. Then rebuild the four entry screens, then
   align the remaining screens in batches. The app is shippable after every step.
2. **Screen by screen from the HTML.** Rewrites each view from its export file. It
   throws away the shared kit the last restyle built, mixes two palettes for weeks,
   and touches behaviour in every file.
3. **Tokens only.** Cheapest, but leaves the sign-in and onboarding layouts, which are
   the screens the owner complained about.

The owner approved approach 1 on 2026-12-06.

## The design system, as tokens

`lib/theme/app_color.dart` (`AppColors`) keeps its names; only values change.

| Token | Now | Kiro |
|---|---|---|
| `background` | `#0A0A0A` | `#1D1D1F` |
| `surface` (cards, pills at rest) | `#161616` | `#262629` |
| `surfaceElevated` (sheets, dialogs) | `#1F1F1F` | `#303034` |
| `border` | `#2A2A2A` | `#3A3A3E` |
| `text` | `#F5F5F5` | `#F5F5F7` |
| `textMuted` | `#A3A3A3` | `#AAAAAA` |
| `textFaint` | `#6B6B6B` | `#8E8E93` |
| `brand` (the one accent) | `#E50914` | `#007AFF` |
| `brandDark` | `#B20710` | `#0062CC` |
| `brandSoft` | red 12% | `#007AFF` at 12% |
| `gold` | `#FFC107` | unchanged |
| `partyAccent` | `#FF4D6D` | `#007AFF` (one accent; my call) |
| `hiAnimeSecondary`, `hiAnimeTetradic` (soft rose) | | `#9CC7FF`, `#CFE3FF` (my call) |
| `success`, `warning`, `danger` | | unchanged |

New tokens: `primary action` fill `#F5F5F7` with `#1D1D1F` text (the kit's
`PrimaryButton`); secondary action is `#F5F5F7` at 12% fill with `#F5F5F7` text.
Buttons and pills are full-radius (stadium). Inputs and cards are radius 12, posters
radius 6, sheets top radius 16.

The accent is used only for: the logo, progress bars and scrubbers, the selected
navigation marker, unread dots, links inside running text, and focus. It is never a
large fill and never a button background. A destructive action stays `danger`.

Type: the `k*Style` constants in `lib/widget/ui/ui_tokens.dart` take the export's
scale (Poppins 600 for display 28/36, headline 24/32 and 20/28, title 16/22; Mulish
for body 16/24, 14/20, 12/16 and labels 15/20, 13/18, 11/14 at weight 600). A size
that has no constant gets one there.

No gradients on text, no glow, no blur, no heavy shadow. Overlays on key art are a
plain black linear fade.

Hard-coded colours outside `lib/theme/` (about 65 `Color(0x…)` and 4 `Colors.red`)
are replaced by tokens, except colours that are content, not chrome (the Google
logo, pure black video letterbox, scrims).

System chrome follows: native splash colour, status and navigation bar colours and
the launcher icon background are `#1D1D1F`.

## The name

"Kiro" replaces "Suraj Anime" and "Suraj" in everything a user reads: the Android
label, the iOS display name, the `MaterialApp` title, the Home wordmark, share
texts, the gallery album name, the rating prompt, shelf titles ("Top 10 this week",
"Cartoon on Kiro"), the default viewer name ("Kiro viewer"), and screen-reader
labels. The Play Store listing name is changed by the owner in Play Console.

Everything in the Anti-goals list keeps its current value, including identifiers
that happen to contain "suraj".

## The logo

The mark is the export's rising sun: a blue half-disc with a charcoal "K" cut into
it, sitting on an off-white horizon line (SVG in `docs/design/kiro-stitch/splash/code.html`,
view box 88 × 54). It is drawn in Flutter by one `KiroMark` widget (a `CustomPainter`
from those paths, no new package), used on the splash, the Home header, sign-in and
create-account.

The launcher icon and the native splash image are PNGs generated from the same
geometry by a small script kept in `tool/`, on a `#1D1D1F` background, then applied
with `flutter_launcher_icons` and `flutter_native_splash`. Old Suraj logo assets
that nothing references any more are deleted.

## Rebuilt screens

Each follows its export file exactly in structure, copy and spacing.

- **Splash** (`splash/`): the mark, the wordmark "Kiro" under it, a thin loading
  line at the bottom (track `border`, fill accent). The existing startup logic and
  timing are untouched. The existing "sun rises" motion may stay if it fits the new
  mark; otherwise the mark fades in.
- **Onboarding** (`onboarding/`): three slides, full-bleed art fading to the
  background colour, one headline and one line of body, page dots, "Skip" top right,
  a primary "Next" that reads "Get started" on the last slide. Art comes from the
  app's existing assets; no new images are downloaded from the export.
- **Sign in** (`sign_in/`): small mark and wordmark, "Welcome back", a full-width
  "Continue with Google" button with the Google logo and label, an "or" divider,
  Email and Password fields with labels above them and a show/hide toggle,
  "Forgot password?", a primary "Sign in", and "New here? Create an account" at
  the bottom. Every existing sign-in path keeps working (email, Google, forgot
  password, the errors each can show).
- **Create account** (`create_account/`): a full page, not the current bottom sheet:
  Name, Email, Password, primary "Create account", "Already have an account? Sign in".

## The other screens

Brought in line with their export screen, in batches. For each: layout, spacing,
hierarchy, copy case (sentence case), which kit widget is used. Behaviour does not
change. Bottom navigation labels stay Home, Manga, News, Wallpapers, My List (the
export shortens Wallpapers to "Walls" only because of its sample width; the app
already fits the full word).

1. Home and browsing: `home`, `search`, `categories`, `view_all`, `release_schedule`, `states`.
2. Detail and player: `anime_detail`, `watch_page`, `player`, `player_settings`.
3. Library, manga, news, wallpapers: `my_list`, `downloads`, `watch_history`,
   `manga_home`, `manga_detail`, `manga_reader`, `news`, `news_article`,
   `wallpapers`, `wallpaper_preview`.
4. Social and account: `watch_parties`, `party_room`, `vip`, `notifications`, `settings`.

## Constraints

- GetX module layout; never edit `lib/generated/locales.g.dart`; never import from
  `lib_refrence/`.
- The build machine has 8 GB: one Flutter, Dart or Gradle command at a time. A
  release build must run its own `pub get` step (a `--no-pub` release build fails on
  the generated plugin registrant).
- Tests stay green and `flutter analyze` stays at or below the count at the branch
  point (67).
- The owner's phone is used for a look only when the owner says it is free.

## Left to the builder

- The exact Flutter widgets and how each screen maps onto the kit.
- Whether a legacy alias in `AppColors` is repointed or its call sites are moved to
  a real token.
- Motion details, within the export's rule: only opacity, transform and colour, 120
  to 240 ms.
- Test design, within: tokens and names are pinned by tests of behaviour (what a
  widget resolves to, what a screen says), every rebuilt screen has widget tests for
  its structure and its actions, and existing tests are updated, not deleted, when a
  pinned value changes on purpose.
