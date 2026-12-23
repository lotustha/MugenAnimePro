# Watch screen: two-pane landscape, playhead comments, fullscreen button

Date: 2026-08-20
Status: approved design, not yet implemented
Branch: `feat/player-comment-card`

## Problem

The watch screen has one layout. Turning the phone sideways makes the player
fill the window and leaves the episode list nothing at all — rotation *is* the
fullscreen gesture (`e7fb3ba`). That trades the whole page for a bigger video:
sideways you cannot pick an episode, read a comment, or see which episode is
playing.

Three further faults, found while reading the screen:

1. **Pressing play scrolls the player off-screen.** `getEpisodeInfo` calls
   `scrollToTop()` and then, 300 ms later, `scrollToCurrentEpisode()` — which
   scrolls back *down* to reveal the tapped row. Two behaviours fighting, and
   the video loses.
2. **Fullscreen has no button.** The only route is rotating the device, which is
   undiscoverable and useless to anyone with rotation locked.
3. **Comments are static.** The episode's conversation is fetched once and sits
   there while the video plays past the moments people were talking about.

## Constraint that shapes everything

`_PhoneBody` (`watch_anime_view.dart:179`) carries an explicit warning: both
children stay in the tree in both orientations on purpose, because the player
hosts a live `InAppWebView` and **a moved child is a rebuilt child**. Reparenting
it disposes the platform view, which ends playback mid-episode. `e7fb3ba` exists
because this already happened once.

Any two-pane layout must therefore change the *arrangement* without changing the
player's position in the widget tree.

## Approach

### Layout: one `Flex`, flipped direction

Keep a single `Flex` whose children are always `[playerPane, episodePane]` in
that order, and flip `direction` between `Axis.vertical` (portrait) and
`Axis.horizontal` (landscape).

Same widget type, same child slots, one property changed — Flutter updates the
render object in place and the platform view is never disposed. This is the only
option that provably survives a rotation.

Rejected:

- **`GlobalKey` reparenting between two subtrees.** More layout freedom, but
  `GlobalKey` moves with a platform view are exactly where
  `flutter_inappwebview` is fragile. This is the pattern `e7fb3ba` moved away
  from.
- **Both layouts in a `Stack`, one `Offstage`.** An offstage subtree still
  builds, and it means either two webviews (double memory, double playback) or
  the same reparenting problem.

### Pane sizing: flexible main, constrained rail

The episode pane is `flex: 32` **clamped to 280–380dp**. The player pane takes
the rest.

A raw percentage is the thing that looks right on the phone it was tuned on and
wrong everywhere else. An episode list has a readable width and gains nothing
past it, so on a landscape phone (~1040dp) 32% lands at ~333dp and behaves as a
68/32 split, while on a tablet the rail stops growing and the extra width goes to
the video.

### Video height cap

Landscape on a modern phone is ~480dp tall. A 16:9 video filling a 68% pane is
~398dp tall and leaves ~80dp underneath — not enough for title, prev/next,
servers and comments.

The video is therefore **height-capped at 58% of the pane** and centred
horizontally against the pane background, leaving ~200dp for the stack below.

This cap is only acceptable because comments are playhead-synced rather than a
chat log: a comment that surfaces at its timestamp needs room for one or two
cards, not scrollback. The two decisions depend on each other. **58% is a
starting value to tune on-device.**

## Layout

```
LANDSCAPE                                    flex 68              flex 32
┌──────────────────────────────────────────┬──────────────────────┐  clamp 280-380dp
│  <-                                 [FS]  │  Season 1        v   │
│         ┌────────────────────────┐       │  ┌────────────────┐  │
│         │        PLAYER          │  <=58%│  │ search...      │  │
│         │   (16:9, centred)      │       │  └────────────────┘  │
│         └────────────────────────┘       │  [filler] [grid]     │
│  Death Note 1x21          <  Ep 21  >    │  ──────────────────  │
│  [Dub 1] [Dub 2 Hindi] [Dub 3]           │   Ep 37       locked │
│  ┌────────────────────────────────────┐  │   Ep 21     playing  │
│  │ Hadi But                    @02:00 │  │   Ep 20      watched │
│  └────────────────────────────────────┘  │   Ep 19      watched │
└──────────────────────────────────────────┴──────────────────────┘
   Flex(direction: horizontal)                 own ScrollController
```

Portrait keeps today's single-scroll layout unchanged — player pinned on top,
everything else scrolling beneath it — and gains only the fullscreen button.

## Components

### `_PlayerChrome` — fullscreen button

Gains a fullscreen toggle at the trailing edge, opposite the back arrow. Present
in **both** orientations. `_PlayerChrome` already renders in both, so this is one
button, not two.

Tapping it enters fullscreen **and turns the screen to landscape**, the way a
video app is expected to behave.

`allowFullscreenRotation()` already exists in `orientation_policy.dart` and is
currently unused — it locks to `landscapeLeft`/`landscapeRight`. That is the
primitive, no new orientation code needed.

#### It cannot use the embed's own fullscreen

`orientation_policy.dart` records why rotation became the gesture in the first
place: the abyss-family embeds run inside a wrapper iframe, cross-origin, and
their fullscreen never reaches `onEnterFullscreen`. Asking the iframe to go
fullscreen therefore does nothing on exactly the sources that need it most.

Fullscreen is instead a Flutter-side layout state: the player widget expands to
fill the window. Same result for the viewer, and it works on the wrapped embeds
where the real fullscreen API does not.

#### State machine

| From | Action | Result |
|---|---|---|
| portrait, normal | tap fullscreen | lock landscape via `allowFullscreenRotation()`, player fills window |
| landscape two-pane | tap fullscreen | player fills window, orientation already landscape |
| fullscreen | tap fullscreen, or system back | `allowWatchRotation()`, restore normal layout for whichever way the phone is now held |

Exiting frees rotation rather than forcing portrait: a viewer still holding the
phone sideways lands in the landscape two-pane layout, and one holding it upright
lands in portrait.

#### Collapsing without reparenting

Fullscreen must not disturb the player's position in the tree. The `Flex` keeps
**both** children in both states — the episode pane collapses to `flex: 0` with a
zero-width child rather than being removed, so the player stays child 0. The
under-video stack lives below the player inside the player pane's own column, so
hiding it likewise never moves the player.

**Behaviour change:** rotation alone no longer means fullscreen. Turning the
phone sideways now gives the two-pane layout; the button is the route to a full
window. Existing users will feel this.

### `_EpisodePane` — new

Owns everything list-scoped, and its own `ScrollController`:

- season selector
- episode search field
- filler filter toggle
- **grid/list toggle (new)** — switches the list to a compact number grid, which
  is how you find episode 137 of a long-running series
- the episode list itself

In portrait these controls stay where they are today, inside the single scroll
body.

### Player pane under-video stack

- title + prev/next episode row
- server chips (they change what is playing, so they stay with the player)
- playhead-synced comment card

### Comments: playhead-synced

Uses the machinery already on this branch — `EpisodeCommentTimeline` with
`anchored`, `recent`, and `candidatesAt(seconds)`, already covered by
`test/comment_timeline_test.dart`.

One `/comments/timeline` request per episode. As `playheadSeconds` advances, the
card shows the comments anchored at that second. No polling: the API is plain
REST with no websocket, and a repeating request per open watch screen is real
battery, data and backend load on a streaming app.

### Scroll fix

Remove `Future.delayed(const Duration(milliseconds: 300), scrollToCurrentEpisode)`
from `getEpisodeInfo`.

Revealing the current row becomes `_EpisodePane`'s own job against its own
controller, so it can never drag the page away from the player when playback
starts. `scrollToTop()` stays.

This also removes the last caller that could feed a stale offset into
`scrollToCurrentEpisode`.

## Files

| File | Change |
|---|---|
| `watch_anime_view.dart` | `_PhoneBody` becomes a `Flex`; new `_EpisodePane`; `_PlayerChrome` gains the fullscreen button; `_EpisodeHeader` gains the grid toggle |
| `watch_anime_controller.dart` | `isFullscreen`, `isGridMode` observables; second `ScrollController`; scroll fix; timeline wiring against `playheadSeconds` |

## Testing

Unit-testable, and therefore tested:

- pane width clamp: 32% honoured between 280 and 380dp, clamped outside it
- video height cap arithmetic
- grid/list and filler filter state transitions
- `candidatesAt` against a moving playhead (extend existing tests)

Not unit-testable, verified on-device via `flutter run` with hot reload:

- **rotate mid-playback and confirm the video does not reload** — this is the
  regression that matters most
- fullscreen from portrait turns the screen to landscape and fills it, **without
  reloading the video**
- exiting fullscreen while holding the phone sideways lands in the two-pane
  layout, not portrait
- fullscreen works on an abyss-family embed, where the iframe's own fullscreen
  never fires
- comment cards surfacing at their timestamps

## Open items

- 58% video cap and the 280-380dp clamp are starting values, to tune on-device
- losing rotation-as-fullscreen is a user-visible behaviour change
