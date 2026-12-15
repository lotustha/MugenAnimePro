# Modern native player UI — design

Date: 2026-12-03. Asked by the user: "video player is working but the video player ui is
old school, add full feature for modern video player". Approach A (our own controls on the
existing native player) — proposed, not objected to; the user then set the goal "full app".

## Why

The native player (`lib/app/modules/watch-anime/playback/`) plays reliably, but its overlay
is a centre play button, a time label, a thin scrubber and a gear. It feels dated next to
the new Home. Viewers expect the gestures and controls every modern streaming player has.

## Goals

- A modern overlay with: top bar (back, title + episode, subtitles shortcut, settings,
  overflow), centre transport (−10 / play-pause / +10), bottom bar (time, scrubber, lock,
  speed chip, aspect, next episode, fullscreen).
- Gestures: double-tap left/right seeks ±10 s, repeated taps accumulate ("+30s") with a
  ripple; vertical swipe on the left half = brightness, right half = volume, with a side
  level indicator; long-press = 2× while held ("2× speed" pill); horizontal drag = seek
  with a "+1:20 / 03:12" preview; pinch = zoom to fill.
- Lock: one tap locks every control and gesture; a single lock icon stays to unlock.
- Aspect: Fit / Fill / Zoom cycle (and pinch), remembered globally.
- Next / previous episode buttons (previous only in fullscreen top bar overflow is fine);
  next uses the watch controller's existing up-next path.
- Intro / outro ranges drawn as marks on the scrubber; Skip intro / Skip outro button kept.
- Scrubber: thicker on drag, a time bubble above the thumb while dragging, buffered range.
- One settings sheet: Quality, Subtitles (Off / tracks; text size S/M/L; background on/off),
  Speed (0.5–2×), Server (lists the episode's servers; switching uses `onServerSelected`).
  Choices persist globally (extend `NativePlayerPrefs`).
- Up-next: the existing Flutter card, restyled to match; countdown in the last seconds.
- Buffering: a thin white ring, never red. Errors/fallback unchanged.
- Fullscreen: landscape + immersive (existing state); the top bar shows in fullscreen and
  windowed. Auto-hide after 3 s of playing; stays while paused or a sheet is open.

## Non-goals

Picture-in-picture, background audio / lock-screen controls, casting (user: "dont add these
for now"). Web player UI unchanged. No thumbnail sprite previews (API has none).

## Anti-goals

- Gestures that fight the page: vertical swipes in windowed mode must not block scrolling
  the watch page — brightness/volume gestures only in fullscreen (my call).
- Losing anything the current native player does (fallback, party follow, progress, skip,
  up-next, quality/subtitle persistence).
- Red anywhere except the scrubber's played part and the intro/outro marks' accent.
- Changing system brightness permanently: restore on leaving the player
  (`screen_brightness` application brightness, reset on dispose).

## Look

- Dark scrims top and bottom (black 70% → 0), white icons 24 dp in 48 dp targets, Mulish
  for time and labels (13/600), title Poppins 15/700, episode line Mulish 12 textMuted.
- Centre transport: 56 dp play/pause in a translucent black circle, ±10 icons 36 dp.
- Gesture feedback: rounded translucent pills (black 60%), white text/icons, 150–250 ms
  fades. Respect reduced motion (no ripple scale, fades only).
- Sheets: `AppColors.surface`, radius 16 top, rows 52 dp, selected row = white check.

```
windowed (16:9)
┌──────────────────────────────────────────┐
│ ←  Cyborg 009                   CC  ⚙  ⋮ │
│    E1 · Nora Inu "G"                     │
│        ⟲10       ( ❚❚ )       10⟳        │
│                          [ Skip intro ]  │
│ 03:12 ━━━━━|━━●─────────|────── 26:36    │
│ 🔒   1×   ⤢ Fit        ⏭ Next ep    ⛶    │
└──────────────────────────────────────────┘
```

## Approaches

- **A. Own Flutter controls on the existing `NativePlaybackController`** — chosen. Keeps
  fallback, party, progress, skip, up-next wiring; `screen_brightness` already a dependency;
  adds `volume_controller` only.
- B. chewie / better_player — old-school look or abandoned; they own the controller and
  fight fallback/quality/party.
- C. media_kit + its controls — +20–30 MB, second engine, redo tested work.

## Left to the builder

File split (controls / gestures / sheet / scrubber widgets), animation curves, icon choices
(Material rounded set), how the server list reaches the sheet, test structure.
