# Modern native player UI — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the native player's dated overlay with a modern one (top bar, centre transport, two-row bottom bar, marked scrubber, gestures, lock, aspect, one settings sheet, next episode, restyled up-next) without losing anything the native player does today.

**Architecture:** Our own Flutter widgets over the existing `NativePlaybackController` (spec approach A). New viewer state (fit, lock, subtitle style, 2× boost, sheet open) lives on the controller and in `NativePlayerPrefs`; the overlay is split into focused files (scrubber, gestures, controls, sheet, device levels). The watch page passes what only it knows (title, episode, fullscreen, servers, next episode, overflow) through one `NativePlayerHostUi` value, so every widget is testable with the fake `VideoPlayerPlatform` and no `WatchAnimeController`.

**Tech Stack:** Flutter 3.47, GetX, GetStorage, `video_player` (existing), `screen_brightness` (existing), `volume_controller` (new, the only new package).

**Spec (binding):** `docs/superpowers/specs/2026-12-03-modern-player-ui-design.md`

## Global Constraints

- Worktree `D:\surajanime-home`, branch `feat/unified-home`. Never touch `D:\surajanime`.
- `flutter analyze` must not exceed **119** issues (current baseline). Full suite green before every commit: `flutter test --concurrency=1`. The machine has 8 GB: never run two Flutter/Gradle commands at once.
- Before every commit: `git checkout -- linux macos windows` (pub-get churn in generated plugin files is never committed). Never edit `lib/generated/locales.g.dart`; never import from `lib_refrence/`.
- Every commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- One new dependency: `volume_controller` — pin the latest version that resolves with the pubspec's Flutter SDK (3.7.1 is in the pub cache; its API is `VolumeController.instance` with `getVolume()`, `setVolume(double)`, `showSystemUI`). Nothing else is added.
- No picture-in-picture, background audio / lock-screen controls, casting, or thumbnail previews. The web player (`PlayerWebView`, `PlayerChrome` over it) is unchanged.
- Kept as is: fallback to web + `kNativeFallbackNotice`, watchdog, party follow (`PlaybackSurface`), progress reporting, skip ranges + auto-skip, quality/subtitle/speed persistence, up-next decisions in `WatchAnimeController`.
- Red (`AppColors.brand`) only on the scrubber's played part; intro/outro marks use `AppColors.hiAnimeSecondary` (the accent tint). Buffering = white ring, `strokeWidth: 2`, never red.
- Look: scrims black 70% → 0 top and bottom; white icons 24 dp in 48 dp targets; time and labels Mulish 13/600; title `kDisplayFont` (Poppins) 15/700; episode line Mulish 12 `AppColors.textMuted`; centre play/pause 56 dp in a black-40% circle, ±10 icons 36 dp; feedback pills black 60%, radius 20, white text, 150–250 ms fades; sheets `AppColors.surface`, top radius 16, rows 52 dp, selected row = white check. `MediaQuery.disableAnimationsOf(context)` → fades only, no ripple scale.
- Auto-hide stays the host's `chromeVisible` (3 s, `_kChromeLinger`); controls also stay while paused or while a sheet is open.
- TDD: every task writes failing tests first (widget tests on the shared fake platform for controls and gestures).
- **Copy (exact):**
  - Top bar: tooltips/semantics `Back`, `Subtitles`, `Player settings`, `More`; episode line `E<order> · <title>` (title omitted when empty or equal to the number; no line when there is no episode).
  - Transport: `Back 10 seconds`, `Play`, `Pause`, `Forward 10 seconds`.
  - Bottom bar: `Lock controls`, `Unlock controls`, speed chip `1×` / `1.25×` / `0.5×` …, aspect chip `Fit` / `Fill` / `Zoom`, next button label `Next ep` (tooltip `Next episode`), `Fullscreen` / `Exit fullscreen`.
  - Skip pill: `Skip intro` / `Skip outro` (from the controller, unchanged).
  - Gesture pills: `+10s` / `-10s` (accumulating `+20s`, `+30s` …), `2× speed`, seek preview `+1:20 / 03:12` / `-0:15 / 02:57`, level indicator `NN%`, aspect `Fit` / `Fill` / `Zoom`, lock `Controls locked`.
  - Sheet: rows `Quality`, `Subtitles`, `Speed`, `Server`; values `Auto`, `1080p` …, `Off` or the track `lang`, `Normal` (1×) or `1.5×` …, server `Sub HD-1` / `Dub HD-2` / `Raw …` (same `'<Sub|Dub|Raw> <label>'` as the page chips); subtitle style `Text size` with `Small` / `Medium` / `Large`, and `Background`.
  - Countdown pill `Next episode in <n>`; up-next card keeps `UP NEXT`, `Starts from the first episode`, `Play`, `Not now`.
  - Overflow: `Previous episode` (native only, when there is one), `Switch to web player` / `Switch to native player` (unchanged).

## Review Focus

1. Brightness left changed: leaving fullscreen, leaving the page while fullscreen, or an episode switch rebuilding the player must restore the app brightness the swipe changed. Test in Task 5.
2. Windowed vertical swipes on the video must still scroll the watch page (no vertical recognizer outside fullscreen). Test in Task 4.
3. Locked means locked: double-tap, long-press, horizontal drag, pinch and vertical swipe all do nothing; one tap only reveals the unlock button. Test in Task 4.
4. The 2× hold ends however the finger leaves (lift, cancel, controller replaced by a quality switch) and never persists 2× as the chosen speed. Tests in Tasks 1 and 4.
5. Seeks never land outside the video: accumulated double-taps and horizontal drags clamp to `0 … duration - 1 s`. Test in Task 4.

---

### Task 1: Viewer state — prefs, fit, lock, 2× boost; shared fake platform

**Files:**
- Modify: `lib/app/modules/watch-anime/playback/native_playback_controller.dart` (prefs + controller state)
- Modify: `lib/app/modules/watch-anime/playback/native_player_view.dart` (video drawn with the chosen fit)
- Create: `test/support/fake_video_platform.dart` (move `_FakePlatform` out of `test/native_player_test.dart` as public `FakeVideoPlatform`; add `buildViewWithOptions` → `const SizedBox.expand()` so `VideoPlayer` can be pumped; add `Future<NativePlaybackController> startNativePlayer(FakeVideoPlatform p, {Duration duration = const Duration(seconds: 1400), SkipRange? intro, SkipRange? outro, List<SubtitleTrack> subtitles = const [], NativePlayerPrefs? prefs})` that builds with a no-op host + the 3-variant master, calls `start()`, and registers `addTearDown(c.dispose)`)
- Modify: `test/native_player_test.dart` (import the shared fake; no behaviour change)
- Test: `test/native_player_state_test.dart`

**Interfaces — Produces:**
- `enum VideoFit { fit, fill, zoom }` with `String get label` (`Fit`/`Fill`/`Zoom`) and `BoxFit get boxFit` (`contain`/`fill`/`cover`).
- `enum SubtitleSize { small, medium, large }` with `label` (`Small`/`Medium`/`Large`) and `double get fontSize` (14 / 17 / 21).
- `NativePlayerPrefs` gains `VideoFit fit = VideoFit.fit`, `SubtitleSize subtitleSize = SubtitleSize.medium`, `bool subtitleBackground = true`; keys `nativePlayerFit`, `nativePlayerSubtitleSize`, `nativePlayerSubtitleBg` (enum `name`s); unknown/missing values load as defaults.
- `NativePlaybackController` gains: `final fit = VideoFit.fit.obs`, `subtitleSize`, `subtitleBackground` (Rx, seeded from prefs), `final locked = false.obs`, `final boosting = false.obs`, `final sheetOpen = false.obs`; `void setFit(VideoFit)`, `VideoFit cycleFit()` (fit→fill→zoom→fit, returns the new one), `void setSubtitleSize(SubtitleSize)`, `void setSubtitleBackground(bool)` (each saves via `onPrefsChanged`); `void toggleLock()` (not persisted); `Future<void> startBoost()` (only while playing: player speed 2.0, `speed.value` and prefs untouched) and `Future<void> endBoost()` (player speed back to `speed.value`; no-op when not boosting). `_load` keeps applying `speed.value` and clears `boosting` (Review Focus 4).

- [ ] **Step 1: Failing tests** (`native_player_state_test.dart`, with `GetStorage` initialised on a temp box as the existing prefs tests do, or a fake box):
  - prefs round-trip: fit `zoom`, size `large`, background `false` → `save` → `load` equal; box with `nativePlayerFit: 'banana'` and no other keys → `fit`, `medium`, `true`.
  - `cycleFit()` returns `fill`, `zoom`, `fit` in turn and `onPrefsChanged` saw each.
  - boost: playing at 1.25× → `startBoost()` → last platform speed `2.0`, `speed.value == 1.25`, prefs speed `1.25`; `endBoost()` → last platform speed `1.25`; `startBoost()` while paused → no speed call.
  - boost then `selectQuality('720p')` → `boosting` false and the new controller got speed `1.25` (Review Focus 4).
  - widget: `NativePlayerView` with fit `zoom` → `find.byType(FittedBox)` has `fit: BoxFit.cover` inside a `ClipRect`; after `setFit(VideoFit.fit)` → `BoxFit.contain`.
- [ ] **Step 2:** `flutter test --concurrency=1 test/native_player_state_test.dart` → FAIL (undefined `VideoFit`).
- [ ] **Step 3:** Implement. The video is `ClipRect(SizedBox.expand(FittedBox(fit: fit.boxFit, child: SizedBox(width: size.width, height: size.height, child: VideoPlayer(video)))))`, size falling back to 1920×1080 when zero.
- [ ] **Step 4:** Target test PASS; `flutter test --concurrency=1` all green (existing `native_player_test.dart` unchanged in behaviour); `flutter analyze` ≤ 119.
- [ ] **Step 5:** `git checkout -- linux macos windows`; commit `feat(player): fit, lock, subtitle style and 2× hold in the native player state`.

### Task 2: Scrubber with marks, buffered range and a drag bubble

**Files:**
- Create: `lib/app/modules/watch-anime/playback/player_format.dart`
- Create: `lib/app/modules/watch-anime/playback/native_player_scrubber.dart`
- Test: `test/native_player_scrubber_test.dart`

**Interfaces — Produces:**
- `String formatPlayerTime(Duration d)` — `03:12`, `1:02:03` (today's `_fmt`, moved and made public; `native_player_controls.dart` switches to it).
- `String formatSeekDelta(int seconds)` — `+1:20`, `-0:15`, `+0:00`.
- `String formatSpeed(double s)` — `1×`, `1.25×`, `0.5×`, `2×`.
- `List<(double, double)> scrubberMarks({SkipRange? intro, SkipRange? outro, required Duration duration})` — start/end fractions, clamped to 0…1; a range with `end <= start`, starting at/after the duration, or a zero duration yields nothing.
- `PlayerScrubber({required Duration position, required Duration duration, required Duration buffered, SkipRange? intro, SkipRange? outro, required ValueChanged<Duration> onSeek, VoidCallback? onInteract})` — 32 dp tall hit area; track 3 dp idle / 5 dp while dragging; thumb radius 6 / 8; played `AppColors.brand`, buffered `Colors.white38`, rest `Colors.white24`, marks `AppColors.hiAnimeSecondary` drawn over the track; while dragging a bubble above the thumb shows `formatPlayerTime` of the finger's time (Mulish 13/600, black 60% pill). Tap seeks; drag seeks **once** on release. `onInteract` on every drag update.

- [ ] **Step 1: Failing tests:** `formatPlayerTime(Duration(seconds: 192)) == '03:12'`, `3723 s → '1:02:03'`; `formatSeekDelta(80) == '+1:20'`, `-15 → '-0:15'`; `formatSpeed(1.0) == '1×'`, `1.25 → '1.25×'`, `0.5 → '0.5×'`; `scrubberMarks(intro: SkipRange(89,176), outro: SkipRange(1324,1413), duration: 1400 s)` → `[(89/1400, 176/1400), (1324/1400, 1.0)]`; inverted range and range past the duration → `[]`; zero duration → `[]`. Widget (400 px wide, duration 400 s): drag from x=100 to x=200 → bubble text `03:20` visible mid-drag, `onSeek` not called until release, then called once with ≈200 s (±1 s); tap at x=300 → `onSeek` ≈300 s; zero duration → `SizedBox` height 32, no exception.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement (`CustomPainter` + horizontal-drag/tap `GestureDetector`). **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(player): scrubber with intro/outro marks and a time bubble`.

### Task 3: Overlay — top bar, centre transport, bottom bar, lock, host wiring

**Files:**
- Create: `lib/app/modules/watch-anime/playback/native_player_host_ui.dart`
- Rewrite: `lib/app/modules/watch-anime/playback/native_player_controls.dart` (layout only; the double-tap seek zones stay as they are until Task 4; `showNativePlayerSettings` stays until Task 6)
- Modify: `native_player_view.dart` (takes `hostUi`; buffering ring; captions at `bottom: visible ? 104 : 24`)
- Modify: `lib/app/modules/watch-anime/views/watch_player.dart` — for `native != null`: build `NativePlayerView` inside its own `Obx` with a `NativePlayerHostUi` from the controller; stop drawing `PlayerChrome` over the native player (the overlay has its own top bar, windowed and fullscreen); the `loadingVideo` spinner becomes the white 2 dp ring. Web branch untouched.
- Test: `test/native_player_controls_test.dart`

**Interfaces — Produces:**
- `String? formatEpisodeLine(Episode? e)` (in `native_player_host_ui.dart`) — `E1 · Nora Inu "G"`; `E5` when the title is empty or is `Episode 5`; null when the episode or its order is null.
- `class NativePlayerHostUi { const NativePlayerHostUi({required String title, String? episodeLine, required VoidCallback onBack, required bool fullscreen, required VoidCallback onToggleFullscreen, Widget? overflow}); }` — Task 6 and Task 7 add fields (below).
- `NativePlayerView({required NativePlaybackController player, required NativePlayerHostUi hostUi, required RxBool controlsVisible, required VoidCallback onToggleControls, required VoidCallback onInteract})`.
- Layout: top bar (48 dp row: `Back` · title over episode line · `Subtitles` (only when tracks exist; opens the settings sheet for now) · `Player settings` · `overflow`); centre row `Back 10 seconds` / play-pause / `Forward 10 seconds` (`seekBy(∓10)`); bottom row 1 `formatPlayerTime(position)` · `PlayerScrubber` · `formatPlayerTime(duration)`; bottom row 2 `Lock controls` · speed chip `formatSpeed(speed)` (opens the sheet for now) · aspect chip `fit.label` (calls `cycleFit`) · spacer · `Fullscreen`/`Exit fullscreen`. Skip pill bottom-right above the bars, hidden when locked. Shown when `controlsVisible || !isPlaying || player.sheetOpen`. `SafeArea` only when `hostUi.fullscreen`.
- Locked: everything hidden except a 48 dp `Unlock controls` button (lock icon, black 60% circle) at the left centre, shown with the controls; locking shows the `Controls locked` pill for 1 s.
- While `!ready || isBuffering`: the centre circle holds a 28 dp white ring (`strokeWidth: 2`); with controls hidden the ring shows alone.
- In `WatchPlayer`: `title: controller.mainAnime.title`, `episodeLine: formatEpisodeLine(controller.currentPlayingEpisode.value)`, `onBack: () => Navigator.maybePop(context)` (party confirm preserved), `fullscreen: controller.isAppFullscreen.value`, `onToggleFullscreen: controller.toggleAppFullscreen`, `overflow: PlayerOverflowMenu(controller: controller)`.

- [ ] **Step 1: Failing tests** (fake platform, 1400 s, `MaterialApp`, a fake `NativePlayerHostUi` recording calls): shows `Cyborg 009`, `E1 · Nora Inu "G"`, `00:00`, `23:20`; tap `Forward 10 seconds` → platform seek to 10 s; tap `Back 10 seconds` at 0 → seek 0 s; tap `Back` → `onBack` once; `fullscreen: false` → semantics `Fullscreen`, tap → `onToggleFullscreen`; `fullscreen: true` → `Exit fullscreen`; aspect chip `Fit` → tap → `Fill` → `Zoom` → `Fit`; speed chip `1×`, after `setSpeed(1.5)` → `1.5×`; `Lock controls` → `Cyborg 009`, `Forward 10 seconds` and the scrubber are gone, `Unlock controls` present and `Controls locked` visible; tap `Unlock controls` → controls back; inside intro → `Skip intro` pill, tap → seek 176 s; not initialised → a `CircularProgressIndicator` with `color: Colors.white`, `strokeWidth: 2`; surface 360×202 and 800×360 (fullscreen) → no overflow exceptions. `formatEpisodeLine` unit cases above.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(player): modern overlay with top bar, transport and two-row bottom bar`.

### Task 4: Gesture layer — accumulating double-tap, 2× hold, drag-to-seek, pinch

**Files:**
- Create: `lib/app/modules/watch-anime/playback/native_player_gestures.dart`
- Modify: `native_player_controls.dart` (remove the two `_seekZone`s; `NativePlayerGestures` sits under the controls, feedback pills above the video)
- Test: `test/native_player_gestures_test.dart`

**Interfaces — Produces:**
- `enum TapSide { left, right }`; `sealed class TapDecision` → `PendingToggle()` and `SeekStreak(int totalSeconds)`.
- `class SeekTapAccumulator { SeekTapAccumulator({int step = 10, Duration doubleTapWindow = const Duration(milliseconds: 300), Duration streakWindow = const Duration(milliseconds: 700)}); TapDecision tap(TapSide side, Duration at); }` — a second tap on the same side within `doubleTapWindow` starts a streak (`±step`); each further same-side tap within `streakWindow` of the previous adds `±step`; anything else is a `PendingToggle`. Left is negative.
- `NativePlayerGestures({required NativePlaybackController player, required bool fullscreen, required VoidCallback onToggle, required VoidCallback onInteract, DeviceLevels? levels})` (`levels` used from Task 5).
  - Taps via `onTapUp` (no `onDoubleTap` recognizer): `PendingToggle` → `onToggle` after 300 ms unless a streak cancels it; `SeekStreak(n)` → `player.seekTo(clamp(base + n))` where `base` is the playhead at the streak's start, plus the `+Ns`/`-Ns` pill on that side with a ripple (fade only under reduced motion).
  - Long press: `player.startBoost()` + `2× speed` pill at top centre; end **or cancel** → `endBoost()`.
  - Windowed: `onHorizontalDrag*` only (no vertical, no scale — Review Focus 2). Full width = 90 s; pill `formatSeekDelta(delta) / formatPlayerTime(target)` at centre; one `seekTo` on end.
  - Fullscreen: one `onScale*` handler. Two pointers → pinch: final scale ≥ 1.15 → `setFit(zoom)`, ≤ 0.87 → `setFit(fit)`, pill with the new label. One pointer → locks to horizontal (seek, as above) or vertical (Task 5) once the focal point moves `kTouchSlop`.
  - All seeks clamp to `0 … duration - 1 s` (Review Focus 5). `locked` → only taps, and a tap only calls `onToggle` (Review Focus 3).

- [ ] **Step 1: Failing tests:**
  - accumulator: right taps at 0, 200, 600, 1100 ms → `PendingToggle`, `SeekStreak(10)`, `SeekStreak(20)`, `SeekStreak(30)`; right at 0, 350 ms → two `PendingToggle`s; right 0, left 200 → `PendingToggle` both; left 0, 200 → `SeekStreak(-10)`; right streak then a tap 800 ms later → `PendingToggle`.
  - widget (playing at 100 s of 1400, windowed): single tap → `onToggle` not called at 299 ms, called once by 301 ms; double tap right → seek 110 s, `+10s` visible, no toggle; two more taps → seek 130 s, `+30s`; at 1395 s double tap right → seek 1399 s; at 5 s double tap left → seek 0 s.
  - long press → last speed 2.0 and `2× speed` visible; release → speed back to 1.0; a cancelled long press (gesture cancelled) also restores; `prefs.speed` still 1.0.
  - horizontal drag 80 px of a 400 px width right (delta = `(dx / width * 90).round()`) → pill `+0:18 / 01:58` mid-drag, one seek to 118 s on release; drag past the end → seek 1399 s.
  - windowed vertical drag over the player inside a `ListView` taller than the screen → the list's offset changed (Review Focus 2).
  - fullscreen pinch out (two `TestGesture`s moving apart 2×) → `fit == zoom`, pill `Zoom`; pinch in → `fit`; windowed pinch → fit unchanged.
  - locked: double tap, long press, horizontal drag and pinch → no seek, no speed call, fit unchanged; single tap → `onToggle` (Review Focus 3).
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(player): double-tap seek streaks, 2× hold, drag to seek and pinch to zoom`.

### Task 5: Brightness and volume swipes (fullscreen only), restored on exit

**Files:**
- Modify: `pubspec.yaml` (+ `volume_controller`, pinned per Global Constraints), `pubspec.lock`
- Create: `lib/app/modules/watch-anime/playback/device_levels.dart`
- Modify: `native_player_gestures.dart` (vertical branch of the fullscreen scale handler; side indicator)
- Test: `test/native_player_levels_test.dart`

**Interfaces — Produces:**
- `abstract class DeviceLevels { Future<double> brightness(); Future<void> setBrightness(double v); Future<void> resetBrightness(); Future<double> volume(); Future<void> setVolume(double v); }`
- `class PluginDeviceLevels implements DeviceLevels` — `ScreenBrightness().application` / `setApplicationScreenBrightness` / `resetApplicationScreenBrightness` (the manga reader's calls, each in try/catch); `VolumeController.instance` with `showSystemUI = false`, `getVolume()`, `setVolume()`. Errors are swallowed (a phone without the plugin keeps playing).
- Vertical swipe (fullscreen, unlocked): start x in the left half → brightness, right half → volume; level = start level − dy / height, clamped 0…1 (brightness floor 0.05 like the reader); indicator on the swipe's side: icon (`Icons.brightness_6_rounded` / `Icons.volume_up_rounded`, `volume_off` at 0), a 4×120 dp bar, `NN%` (rounded); fades 600 ms after the finger lifts.
- Restore: the gesture widget remembers that it changed brightness; on `fullscreen` true → false (`didUpdateWidget`) and in `dispose` it calls `resetBrightness()` once. Volume is the system media volume (same as the hardware keys) and is **not** restored.

- [ ] **Step 1: Failing tests** (fake `DeviceLevels` starting at brightness 0.5, volume 0.4; fullscreen 800×360):
  - swipe up 180 px on the left half → last brightness ≈ 1.0 (0.5 + 0.5), indicator `100%`; swipe down 360 px on the right half → volume 0.0 and the mute icon.
  - windowed: the same swipes → no `setBrightness`/`setVolume` calls.
  - locked: no calls.
  - after a brightness swipe, rebuild with `fullscreen: false` → `resetBrightness` called once; unmount while fullscreen → called once (Review Focus 1); no swipe → never called.
- [ ] **Step 2:** `flutter pub add volume_controller` (pin the resolved version without a caret if analyze/tests need stability), then run the test → FAIL. **Step 3:** Implement; `NativePlayerView` passes `PluginDeviceLevels()` by default. **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** `git checkout -- linux macos windows`; commit `feat(player): brightness and volume swipes in fullscreen`.

### Task 6: One settings sheet — quality, subtitles + style, speed, server

**Files:**
- Create: `lib/app/modules/watch-anime/playback/native_player_sheet.dart` (moves `showNativePlayerSettings` out of `native_player_controls.dart`, replacing the chip layout)
- Create: `lib/app/modules/watch-anime/playback/player_servers.dart`
- Modify: `native_player_host_ui.dart`, `native_player_controls.dart` (CC → Subtitles page, speed chip → Speed page, gear → root), `native_player_view.dart` (caption style), `watch_player.dart` (pass servers)
- Test: `test/native_player_sheet_test.dart`

**Interfaces — Produces:**
- `class PlayerServerChoice { const PlayerServerChoice(this.server, this.label); final Server server; final String label; }`; `List<PlayerServerChoice> playerServerChoices(EpisodeInfo info)` — sub, dub, raw in that order, labels `'Sub ${s.label}'`, `'Dub ${s.label}'`, `'Raw ${s.label}'`.
- `NativePlayerHostUi` gains `List<PlayerServerChoice> servers = const []`, `String? selectedServerId`, `void Function(Server)? onSelectServer`. `WatchPlayer` passes `playerServerChoices(controller.currentPlayEpisodeInfo.value)`, `controller.currentSelectedServer.value.id`, `controller.onServerSelected`.
- `enum PlayerSheetPage { root, quality, subtitles, speed, server }`; `Future<void> showNativePlayerSettings(BuildContext context, NativePlaybackController player, NativePlayerHostUi hostUi, {PlayerSheetPage page = PlayerSheetPage.root})` — sets `player.sheetOpen` true, false on close (the caller then calls `onInteract`).
- Root rows (52 dp, value right-aligned in `textMuted`, chevron): `Quality` (hidden when `qualities` is empty), `Subtitles` (hidden with no tracks), `Speed`, `Server` (hidden with fewer than 2 servers). Sub-page: back chevron + page title, rows with a white check on the selected one. Subtitles page: `Off` + each track `lang`, then `Text size` with `Small` / `Medium` / `Large` (selected = white fill, black text) and a `Background` switch. Speed: `kPlaybackSpeeds`, `Normal` for 1.0. Picking a quality/subtitle/speed applies and returns to root; picking a server calls `onSelectServer(server)` and closes the sheet (playback resumes at the playhead through the existing `startAt`).
- Captions: font `subtitleSize.fontSize`; background on → today's black-70% box; off → no box, text shadow `blurRadius: 4` black.

- [ ] **Step 1: Failing tests:** `playerServerChoices` on an info with 2 sub, 1 dub, 0 raw → labels `Sub HD-1`, `Sub HD-2`, `Dub HD-1` in order. Sheet: root shows `Quality Auto`, `Subtitles English`, `Speed Normal`, `Server Sub HD-1`; tap `Speed` → `1.5×` → back on root with `Speed 1.5×`, platform speed 1.5, prefs saved; `Quality` → `720p` → new controller on the 720 URI; `Subtitles` → `Off` → `subtitle.value == null`; `Large` → captions render at 21; `Background` off → no caption `DecoratedBox`; `Server` → `Dub HD-1` → `onSelectServer` got that server and the sheet is gone; 1 server → no `Server` row; no tracks → no `Subtitles` row and no CC button. `sheetOpen` true while open, false after; controls stay shown while the sheet is open even with `controlsVisible` false.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** PASS + full suite + analyze.
- [ ] **Step 5:** Commit `feat(player): one settings sheet with quality, subtitles, speed and server`.

### Task 7: Next / previous episode, countdown, restyled up-next card

**Files:**
- Modify: `native_player_host_ui.dart`, `native_player_controls.dart` (next button, countdown pill)
- Modify: `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart` — `UpNext? get nextUp` (`resolveUpNext(navList: _navList(), current: currentPlayingEpisode.value, seasons: seasonList, currentSeason: selectedSeason.value)`), `Future<void> playNextEpisode()` (→ `playUpNext(nextUp)`; no-op when null), `void playPreviousEpisode()` (→ `getEpisodeInfo(episode: previousPlayingEpisode.value!)` when set).
- Modify: `watch_player.dart` — `PlayerOverflowMenu` becomes `PopupMenuButton<PlayerMenuAction>`; `UpNextCard` takes callbacks and is restyled.
- Test: `test/native_player_next_test.dart`

**Interfaces — Produces:**
- `NativePlayerHostUi` gains `VoidCallback? onNextEpisode` (null hides `Next ep` and the countdown). `WatchPlayer` passes `controller.nextUp == null ? null : controller.playNextEpisode` (read inside the native `Obx`, so it follows episode/season/filler changes).
- Countdown pill `Next episode in <n>` (n = whole seconds left, 10…1) bottom-right above the bars while playing, `onNextEpisode != null`, remaining ≤ 10 s; tap → `onNextEpisode`. It only informs: the end of the video still goes through `onEpisodeFinished` (VIP auto-advance, ad-supported card), so no ad is ever triggered without a tap.
- `enum PlayerMenuAction { previousEpisode, switchToWeb, switchToNative }`; `Previous episode` listed only when native is on screen and `previousPlayingEpisode.value != null`; the switch item and its visibility rule unchanged.
- `UpNextCard({required UpNext next, required VoidCallback onPlay, required VoidCallback onDismiss})` — black 60% backdrop, centred panel (max width 340, `AppColors.surface`, radius 16, padding 20): `UP NEXT` Mulish 11/700 `textMuted` letter-spacing 1.6, label Poppins 15/700 white, `Starts from the first episode` for a season jump, `Play` with a white background and black text (no red), `Not now` white70. Label logic (`_label`) unchanged.

- [ ] **Step 1: Failing tests:** host with `onNextEpisode` → `Next ep` visible and tap calls it; null → absent; at 1392 s of 1400 playing → `Next episode in 8`, tap calls `onNextEpisode`; at 1380 s → no pill; `onNextEpisode` null at 1395 s → no pill. `UpNextCard` with `UpNext.inThisSeason(Episode(order: 2, title: 'Kanojo'))` → `UP NEXT`, `Episode 2 · Kanojo`, tapping `Play` / `Not now` calls the right callback; the `Play` button's resolved background is `Colors.white`; season jump shows `Starts from the first episode`. (`nextUp`/`playPreviousEpisode` are thin wrappers over the already-tested `resolveUpNext` and `getEpisodeInfo`; verified on device in Task 8.)
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** PASS + full suite + analyze (existing up-next / party tests unchanged).
- [ ] **Step 5:** Commit `feat(player): next episode button, countdown and a restyled up-next card`.

### Task 8: On-device verification + docs

**Files:** Modify `CLAUDE.md` (Video Playback: the native overlay's files and gestures; `volume_controller`). Screenshots go to the scratchpad only.

- [ ] **Step 1:** `flutter build apk --release` (nothing else running), then `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe -s RZCY308GP1A install -r build\app\outputs\flutter-apk\app-release.apk`; launch `com.surajanime.watch`.
- [ ] **Step 2:** Open a Sub/Dub title on the native player. Episodes may be behind the ad gate: if the unlock dialog appears, **stop and ask the user to unlock it** — never tap `Watch ad` yourself. Prefer an already-unlocked / watched episode.
- [ ] **Step 3:** Screenshot (`adb exec-out screencap -p > <scratchpad>\player-*.png`) and read each: windowed overlay (top bar with title + `E<n> · …`, transport, both bottom rows, intro mark on the scrubber), fullscreen overlay, the settings root and Subtitles page, the `Skip intro` pill around 1:29, locked state, `Zoom` after the aspect chip. Drive gestures with `adb shell input` (`tap` twice quickly on the right third → `+10s`; `swipe` vertical on the left half in fullscreen → brightness indicator; `swipe x y x y 1500` long press → `2× speed`). Leave fullscreen and confirm brightness returned.
- [ ] **Step 4:** Check `adb logcat -d | findstr /i "FATAL flutter"` is clean; play to the last 10 s (seek there) → `Next episode in …`; at the end the up-next card (ad-supported account) shows the white `Play`. Fix anything the screenshots show (each fix TDD'd and committed in its owning task's style).
- [ ] **Step 5:** Update `CLAUDE.md`; full suite + analyze; `git checkout -- linux macos windows`; commit `docs: modern native player overlay`.
