# Built-in player controls

The layout of the built-in (native) player's controls after the settings gear
was removed (December 2026). Ported from NooN (`20a51bf`), which has the same
files; Kiro differs only where noted **(Kiro)**: its own look (AppColors and
KiroTokens, not NooN's cyan), a `Prev ep` button (it was in Kiro's old ⋮
menu), and Sub/Dub catalogues.

Code: `playback/native_player_controls.dart` (bars, buttons, label fitting),
`playback/native_player_sheet.dart` (pickers), `playback/native_player_host_ui.dart`
(what the page hands in). Tests: `test/native_player_controls_layout_test.dart`,
`test/native_player_sheet_test.dart`, `test/native_player_controls_test.dart`.

## Principles

- No settings menu and no overflow (⋮) menu. Every option is a button in one
  of the two bars, and each opens its own picker (or acts at once).
- Upright (portrait, the windowed 16:9 player): **icons only**. Each has a
  tooltip, a TalkBack label (its name) and value (its setting), and where the
  value helps a tiny badge (KiroTokens.primary, dark words) on its top-right corner.
- Sideways (landscape: fullscreen, or the two-pane page): **icon + words**,
  e.g. `Quality Auto (720p)`. Whether the screen is sideways is
  `MediaQuery.orientationOf(context)`, not the player's own shape (the
  windowed 16:9 player is wider than tall too).
- Every touch target is at least 48 × 48 dp (icons: 48 dp square; labelled
  chips: a 36 dp chip inside a 48 dp tall target).
- Nothing overflows: upright, the icons fit a 320 dp row; sideways, when the
  words do not all fit, buttons give their words up one at a time (lowest
  rank first, see below) and become icons — never hidden, never a menu.
  The badge text never scales with the system text size (the tooltip and
  TalkBack carry the value at the viewer's size); all other text does.
- Unchanged: auto-hide, tap to show/hide, double-tap seek, 2× hold, drag
  seek, pinch, brightness/volume swipes (fullscreen), Skip intro/outro pill,
  `Next episode in N` countdown, lock mode.

## Layout

```
┌──────────────────────────────────────────────────────────────────────┐
│ ←  Title                    [Audio] [Subtitles] [Server] [Web player] │  top bar, 48 dp
│    E12 · episode title                                                │
│                                                                      │
│                    ⟲10        ( ▶ )        10⟳                       │  transport
│                                                                      │
│ 03:12 ━━━━━━━━━━━━━━━━━━━━●──────────────────────────────── 23:20     │  scrubber row
│ [Lock] [Speed] [Quality] [Aspect]    [Prev ep] [Next ep] [Fullscreen] │  button row, 48 dp
└──────────────────────────────────────────────────────────────────────┘
```

Top bar, left to right — *what is being played*:

| # | Button | Shown when | Icon | Upright badge | Sideways words | Tap |
|---|--------|-----------|------|---------------|----------------|-----|
| – | Back | always | `arrow_back_rounded` | – | (icon only) | page back (`Navigator.maybePop`) |
| – | Title + episode line | always | – | – | – | – (takes the rest, ellipsised; ≥ 96 dp kept) |
| 1 | Audio | ≥ 2 audio tracks | `audiotrack_rounded` | language code, `HI` | `Audio Hindi` | Audio picker |
| 2 | Subtitles | the stream has subtitle tracks | `closed_caption_rounded` (on) / `closed_caption_off_rounded` (off) | – | `Subtitles English` / `Subtitles Off` | Subtitles picker |
| 3 | Server | ≥ 2 servers | `dns_rounded` | – | the server's own label, `Dub HD-1` | Server picker |
| 4 | Web player | the page offers it | `public_rounded` | – | `Web player` | switches this episode to the web player at once |

Bottom button row, left group — *how it plays*:

| # | Button | Shown when | Icon | Upright badge | Sideways words | Tap |
|---|--------|-----------|------|---------------|----------------|-----|
| 5 | Lock | always | `lock_open_rounded` | – | `Lock` | lock mode |
| 6 | Speed | always | `speed_rounded` | `1.5×` (only when not 1×) | `Speed 1×` | Speed picker |
| 7 | Quality | the master offers qualities | `high_quality_rounded` | `AUTO` or `720p` | `Quality Auto (720p)` / `Quality 720p` | Quality picker |
| 8 | Aspect | always | `aspect_ratio_rounded` | – | `Aspect Fit` | cycles Fit → Fill → Zoom |

Then a spacer, then the right group:

| # | Button | Shown when | Icon | Sideways words | Tap |
|---|--------|-----------|------|----------------|-----|
| – | Previous episode **(Kiro)** | something comes before | `skip_previous_rounded` | `Prev ep` | plays the previous episode |
| 9 | Next episode | something follows | `skip_next_rounded` | `Next ep` | the page's up-next path (same unlock rules) |
| – | Fullscreen / Exit fullscreen | always | `fullscreen_rounded` / `fullscreen_exit_rounded` | (icon only) | page fullscreen toggle |

Tooltips / TalkBack names: `Back`, `Audio`, `Subtitles`, `Server`,
`Switch to web player`, `Lock controls`, `Speed`, `Quality`, `Aspect`,
`Previous episode`, `Next episode`, `Fullscreen` / `Exit fullscreen`. Each button is keyed
`ValueKey('control-<key>')` with keys `audio subtitles server web lock speed
quality aspect previous next`.

### Label fitting (sideways)

Each bar fits its own words: the top bar has its width less Back (48) and a
96 dp title minimum; the button row has its width less Fullscreen (48). A
labelled button is `2 + 10 + 1 + 20 (icon) + 6 + text (≤ 150) + 10 + 1 + 2` dp
(text measured with the viewer's text scale and the page's text style, whose
letter spacing counts); an icon button is 48 dp. While
the total is too wide, the button with the lowest **rank** still showing words
gives them up:

| Bar | Rank (lowest gives up first) |
|-----|------------------------------|
| Top | Web player 1, Server 2, Subtitles 3, Audio 4 |
| Bottom | Prev ep 0 **(Kiro)**, Lock 1, Aspect 2, Next ep 3, Speed 4, Quality 5 |

At 915 × 412 and on a 2340 × 1080 px phone (891 × 411 dp, 36 dp cutout) every
button keeps its words at 1× text; at 1.3× the low ranks become icons and
`Quality …` keeps its words.

## Pickers

One per option, opened by its button; the controls stay up while one is open
(`sheetOpen`), and are revealed again when it closes.

- **Upright:** a modal bottom sheet, Kiro's sheet surface
  (`AppColors.surface`), 16 dp top corners, at most 85 % of the screen height.
- **Sideways:** a panel sliding in from the right edge (200 ms, ease-out
  cubic; no slide with reduced motion), full height, `45 %` of the width
  clamped to 280–360 dp, 16 dp left corners, a `black38` scrim; tap outside
  closes.
- Both: a 52 dp header with the title (`Quality`, `Audio`, `Subtitles`,
  `Speed`, `Server`) and a 48 dp `Close` button; then 52 dp rows, the picked
  one with a check (`AppColors.text`) and announced as selected. Picking a row applies it
  and closes the picker.

Contents:

- **Quality:** `Auto (1080p)` first — Auto with the height it is playing at
  now, snapped to a listed quality within 10 % — then each quality, highest
  first. Every video starts on Auto (new episode, server switch, player
  switch, resume); a quality picked here is kept for this episode only (the
  page passes it to the next player of the same episode) and is never stored.
- **Audio:** the stream's tracks by name. Hindi is picked automatically at
  start (see below); a track picked here is kept for the rest of the app
  session. If a reload leaves one track: "This stream has one audio track".
- **Subtitles:** `Off`, each track; then `Text size` chips (Small / Medium /
  Large, 44 dp tall, Kiro's off-white pill when picked) and a `Background` switch — those two
  apply without closing.
- **Speed:** `0.5×`, `0.75×`, `Normal`, `1.25×`, `1.5×`, `2×`.
- **Server:** the episode's servers (`Sub HD-1`, `Dub HD-1`, …, matched by
  `Server.id` in Kiro); picking one
  closes the picker and hands over to the page.

## Hindi audio first

`playback/audio_track_picker.dart` (`pickStartAudio`, `isHindiAudio`): on
every start, quality switch, server switch and resume the stream is put on,
in order: the track picked in this episode → the language the viewer picked
by hand earlier in this app session (in memory only) → the first Hindi track
(language `hi`/`hin`, or a label containing `Hindi`/`हिन्दी`/`हिंदी`, any case)
→ a language saved by an earlier session. The offline player applies the same
rule to multi-track downloads. The web player does too for JW Player pages
(`webAudioPreferenceJs` in `lib/app/utils/web_player_scripts.dart`); a track
picked in the page's own menu is reported back (`onAudioPicked`) and becomes
the session pick. Wrapped embeds are cross-origin: out of reach.

**(Kiro)** Sub and Dub titles follow the same rule: a stream with a Hindi
track starts on it; one without keeps the catalogue's own default (Japanese
on Sub, English on Dub) unless the viewer picked or saved another language.

## Web handover (Kiro sources)

`webHandoverJs` and `webAudioPreferenceJs` run only in a direct embed's page
(the watch page skips wrapped embeds). In Kiro that is fireplayer (the Hindi
catalogue's servers: JW Player 8, fully covered) and any other direct embed
such as ravok, which gets the bare `<video>` fallback unless it runs JW.
megaplay and anikoto's vidtube / vidwish / vidstream players (Sub/Dub) and
abyss are wrapped in a cross-origin iframe: no handover start and no audio
pick there; the page starts itself as before.
