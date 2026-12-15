# Native player, with the web player as an option — design

Date: 2026-12-02. Asked by the user: "our api can provide the direct m3u8 video for
native play, make option for iframe or native, with native default".

## Why

Every episode plays today inside `flutter_inappwebview` (`PlayerWebView` in
`lib/app/modules/watch-anime/views/watch_player.dart`) loading the host's embed page.
That means the host's own controls and pop-ups, JavaScript injected for progress,
fullscreen and up-next, slower start, and no control over quality or subtitles. The
anikoto API already hands us the direct stream, so we can play it ourselves.

## What the APIs give (verified 2026-12-02)

**Sub/Dub (anikoto)** `GET {anikotoApi}/watch/<episodeId>?type=softsub|dub`:

```json
{ "isDub": false,
  "intro": [89, 176], "outro": [1324, 1413],
  "results": [ {
    "name": "Anikoto HD-1 (SoftSub)",
    "iframe": "https://megaplay.buzz/stream/s-2/659502/sub?s=tcdn",
    "sources": [ { "file": "https://fetch.nexabloom.top/.../master.m3u8", "type": "hls" } ],
    "subtitles": [ { "url": "https://api.mugenstream.fun/proxy/fetch?url=...eng.vtt...", "lang": "English", "type": "soft" } ],
    "headers": { "Referer": "https://megaplay.buzz/" } } ] }
```

- All four servers returned `sources`. The master playlist is **403 without the
  `Referer` header**, 200 with it, and lists 1080p / 720p / 480p variants. Segment
  URLs are on other hosts with disguised extensions (`.jpg`, `.html`): ExoPlayer
  sniffs the content, but the headers must go on every request, not just the master.
- Subtitles are WebVTT through Mugen's proxy (no header needed).
- `intro` / `outro` are `[start, end]` seconds for the episode.
- `AnikotoSource._watch` / `anikotoServers` currently read only `name` and `iframe`.

**Hindi (hindianime)**: servers are embed URLs. The fireplayer embeds already
resolve to a signed HLS link in the app — offline downloads do it
(`fetchVideo` in `lib/app/data/offline/fireplayer_client.dart` → `securedLink`).
Other Hindi embed hosts have no direct stream: they stay on the web player.

**Already in the app:** `video_player` (ExoPlayer on Android) is a dependency and the
offline player (`lib/app/modules/offline-player/`) already plays HLS with it; HLS
parsing (`HlsMaster`, `HlsMedia` in `lib/app/data/offline/hls_playlists.dart`).

## Goals

- Episodes play in a native player by default wherever a direct stream exists.
- Settings → Playback → **Player**: `Native (recommended)` / `Web player`. Default
  Native. Persisted.
- Anything native can't play falls back to the web player by itself, for that
  episode only, with a one-line notice — never a dead screen.
- Everything the web player does today keeps working in native: resume position,
  watch progress + history sync, auto-next / up-next card, auto-skip intro/outro,
  watch party follow (play/pause/seek), comments anchored to time, fullscreen,
  ads behaviour.

## Non-goals

- Downloads: unchanged (they already resolve streams themselves).
- Casting / PiP / background audio: not in this change.
- iOS: the app ships Android; native code paths must not break the iOS build, nothing more.

## Anti-goals

- A native failure that leaves the viewer on a black box (must fall back within a
  bounded time).
- Native losing a feature the web player has (party sync, progress) — then it is
  not a fair default.
- Leaking the stream headers to the wrong host (send the server's `headers` only to
  that server's stream requests).

## Design

### Data

- `Server` (`lib/app/model/episode_info.dart`) gains optional
  `List<StreamSource> sources` (`file`, `type`), `List<SubtitleTrack> subtitles`
  (`url`, `lang`), `Map<String,String> headers`. JSON round-trip keeps them (stored
  selections still parse when they are absent).
- `EpisodeInfo` gains `SkipRange? intro`, `SkipRange? outro` (anikoto fills them;
  Hindi leaves null).
- `anikotoServers` fills the new fields from each result; `AnikotoSource.servers`
  passes `intro`/`outro` up (both audio types answer them; take the first non-null).

### Choosing the surface

`PlaybackResolver.resolve(Server server, PlayerPreference pref)` →
`NativePlan(url, headers, subtitles)` or `WebPlan(embedUrl)`:

1. `pref == web` → web.
2. server has an `hls` source → native with that file and the server's headers.
3. server is a fireplayer embed (`fireplayerVideoId != null`) → call `fetchVideo`;
   `securedLink` → native with `fireplayerHeaders(embedUrl)`; any error → web.
4. otherwise → web.

Pure and unit-tested; the fireplayer call is injected.

### Native surface

- New `NativePlayerView` + `NativePlaybackController` (wraps one
  `VideoPlayerController.networkUrl(url, httpHeaders: headers,
  formatHint: VideoFormat.hls)`).
- Controls (our own, dark, red only on the scrubber's played part): play/pause,
  double-tap left/right = −10/+10 s, scrubber with buffered range, time, fullscreen
  (landscape + immersive, reusing the controller's existing fullscreen state), and a
  settings sheet: **Quality** (`Auto` = master, or a variant parsed with `HlsMaster`;
  switching reloads that variant at the current position), **Subtitles** (`Off` + each
  track; default English when present; VTT fetched once and parsed to a
  `ClosedCaptionFile`), **Speed** (0.5–2×). Choices persist globally.
- **Skip intro / Skip outro** button while the playhead is inside a range; when the
  app's existing auto-skip setting is on, it jumps automatically and calls
  `noteAutoSkipped` (same toast as today).
- Progress: a 1 s ticker calls `controller.updateWatchProgress(fraction,
  positionSeconds:)` and `onPlaybackStateChanged(paused)`; completion calls
  `onEpisodeFinished()` — the same three entry points the web player's JS handlers
  use, so history, resume, up-next and party logic don't change.
- Resume: seeks to the saved position once initialised (same source of truth the
  web player's resume uses).

### One control surface for the controller

`WatchAnimeController` implements `PartyFollowTarget` today by sending JavaScript to
the webview (`seekTo`, `pause`, `play`, `canSeek`, `playheadSeconds`, `paused`). Those
become delegations to an active `PlaybackSurface` (`WebPlaybackSurface` keeps today's
JS, unchanged; `NativePlaybackSurface` calls the video controller). `canSeek` is
`true` for native. The up-next card and in-page up-next button: native uses the
Flutter card in both windowed and fullscreen (no injected HTML).

### Fallback

- Native init error, or no first frame within **8 s**, or a fatal playback error →
  switch that episode to the web player for the same server, show "Playing in the web
  player — this server's stream didn't load", and keep the user's preference
  unchanged.
- The player's overflow menu has "Switch to web player" / "Switch to native player"
  for the current episode only.

### Settings

`GeneralSettings` gains `playerMode` (`native` | `web`, default `native`,
`fromJson` defaults missing to `native`). Settings page: a "Playback" group with a
two-option selector "Player" — `Native (recommended)` / `Web player`, subtitle
line "Native is faster and lets you pick quality and subtitles. Use the web player if
a server won't play." Remove the temporary `SNIFF` probe in `watch_player.dart`.

## Approaches considered

- **A. `video_player` (ExoPlayer) + own controls** — chosen. Already a dependency and
  proven in the offline player; HLS + headers supported; small APK cost.
- **B. `media_kit` (libmpv)** — more formats and built-in track switching, but adds
  ~20–30 MB native libs per ABI and a second player stack next to the offline one.
- **C. Keep the webview, inject a cleaner `<video>` page pointing at the m3u8** — no
  native gains (still WebView), keeps the JS bridge fragility.

## Left to the builder

- Control layout details, animation, icon choices (Material icons, consistent set).
- VTT parsing (prefer `video_player`'s `WebVTTCaptionFile`).
- Where exactly the surface switch sits in `watch_anime_view.dart`.
