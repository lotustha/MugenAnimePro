# Watch party: host sync, VIP episode control, join-ad session pass

Date: 2026-09-01. Extends `2026-08-31-watch-party-design.md` (the room, chat,
polling and FCM nudge described there are assumed and unchanged unless stated).

## 1. Summary and goals

Members of a watch party follow the host: when the host changes episode the
room moves with them, and members' playback tracks the host's time and
pause state. Only a **VIP host** can move the room. Non-VIP viewers pay for
membership with one rewarded ad **when joining**; that ad is a **session
pass** covering every episode the host moves to while they stay in the party.

Decisions the user made explicitly (do not re-litigate):

- Continuous follow (episode + time + pause), not episode-only.
- VIP host only may switch episodes; guests never move the room.
- Join ad is a session pass; no per-episode gates while following.

Non-goals: guest-initiated episode votes, multiple hosts, sub-second sync,
any change to the embed hosts or nginx.

## 2. Rules

### 2.1 Who moves the room
- Host **and** `proUntil >= today` (server-verified): may switch episodes;
  the room follows.
- Host, not VIP: the episode picker on the watch page is **locked while a
  party is mounted** (lock icon; tap → "Go VIP to change episodes while
  hosting" → VIP page). Ending the party unlocks it. The server also refuses
  an episode change from a non-VIP host (403) so a stale client cannot bypass.
- Guests: tapping another episode while **following** asks "Stop following
  the host?" — *Stop following* → Free watch (member stays in chat,
  playhead independent); *Keep following* → nothing happens.

### 2.2 Follow modes (per member, client-side state)
- **Following** (default on join and on the host's episode switch): the
  follow engine (§5) drives episode, time and pause.
- **Free watch**: engine disabled; chat/presence unchanged. A room-header
  chip toggles between the two; switching back to Following re-syncs
  immediately.
- **Episode only**: automatic degradation when the current embed cannot be
  seeked (§5.4). Chip reads "Following host · episode only".
- The host is never in follow mode.

### 2.3 Join-ad session pass
- Applies to every join path (strip circle tap, View-all row, invite code,
  deep link) when `AdsService.adsEnabled` is true (i.e. ads on globally and
  the user is not VIP). VIP and ads-off users join directly.
- Dialog (reuses the unlock dialog's style, new copy): title "Join this watch
  party", body "Watch a short video to join, or go VIP to join every party
  with no ads." Actions: *Watch ad* → rewarded ad → on reward, join proceeds;
  *Go VIP* → VIP page (no join); dismiss → no join, no notice.
- Reward result `null` (ads unavailable) is treated as **granted** — the
  same leniency the episode unlock applies (`showRewardedAd` doc).
- **Pass semantics:** `PartyPasses` (in-memory, `Set<int>` of party ids,
  cleared on app restart). While `PartyPasses.has(partyId)` and the member is
  in that room, the watch page's per-episode unlock gate is **not shown** for
  the party's current episode (host switches included). Leaving or being
  removed drops the pass; rejoining costs another ad. Hosting never needs a
  pass (the host is already on an episode they could play).
- Free users cannot use the pass to browse: the gate suppression is keyed on
  `episodePath == party.episodePath` at the time of the check, so an episode
  the member picks in Free watch still meets the normal unlock gate.

## 3. Backend (`party.php`, additive; schema in `watch_party_schema.sql`)

### 3.1 Schema
```
ALTER TABLE watchParties
  ADD COLUMN hostPlayheadSeconds INT NULL,
  ADD COLUMN hostPaused TINYINT NOT NULL DEFAULT 0,
  ADD COLUMN hostStateAt DATETIME NULL;
```
`episodePath` (and `animeTitle`, `detailUrl`, `posterUrl`) become mutable by
the host's episode switch.

### 3.2 `poll` (extended; same action, same auth)
Request, host uid only (ignored for other members):
- `playheadSeconds` (existing), `paused` (0/1), `episodePath`, and when the
  anime changed too: `animeTitle`, `detailUrl`, `posterUrl`.

Server, when caller is the host:
1. Store `hostPlayheadSeconds`, `hostPaused`, `hostStateAt = NOW()` on every
   host poll (cheap single-row update, same statement as the heartbeat).
2. If `episodePath` differs from the row: require `partyIsVip(hostUid)`,
   else `fail(403, 'Go VIP to change episodes while hosting.')`. On success
   update the episode columns, `insertSystemMessage(... "moved to Ep N")`
   (label derived server-side from the path, same regex as the client's
   `partyEpisodeLabel`), `invalidateListCache()`, and send the party nudge.

Response (every caller) gains:
```
"host": {"episodePath": "...", "animeTitle": "...", "detailUrl": "...",
         "posterUrl": "...", "playheadSeconds": 812, "paused": false,
         "ageSeconds": 3}
```
`ageSeconds = NOW() - hostStateAt` (null → `playheadSeconds` null). Old
clients ignore the block.

### 3.3 Cadence
Host: poll every **5 s** while a party is mounted. Followers: every **5 s**.
Free-watch members and the list page: unchanged (15 s / nudge). Nudge
coalescing (1 s window) is unchanged; an episode switch is one nudge.

## 4. Client — models and services
- `WatchParty` gains nothing new; `PartyPollResponse` gains `HostState?`
  (`episodePath`, `animeTitle`, `detailUrl`, `posterUrl`, `playheadSeconds`,
  `paused`, `ageSeconds`).
- `WatchPartyService.poll(...)` accepts `paused`, `episodePath`, and the
  optional anime fields; the controller passes them only when it is the host.
- `PartyPasses` (`lib/app/utils/party_passes.dart`, pure, tested): `grant`,
  `revoke`, `has`.
- `joinAndOpenParty` / join-by-code / `openWatchParty` gain the pass gate:
  `await PartyJoinGate.pass(partyId)` (returns false → abort silently).

## 5. Client — follow engine

### 5.1 Inputs the watch page already has
`playheadSecondsProvider` (host's current time). Added: `pausedProvider`
(from the injected `timeupdate`/`pause`/`play` listeners — the bridge posts
`paused` alongside `currentTime`), `episodePathProvider` (current episode's
site-relative path), and a `canSeek` flag: true only for top-document embeds
(the existing "wrapped/cross-origin" detection in `WatchAnimeController`).

### 5.2 `PartyFollowPolicy` (pure, `lib/app/utils/party_follow_policy.dart`)
```
FollowAction decide({
  required HostState host, required String myEpisodePath,
  required int? myPlayhead, required bool myPaused,
  required bool canSeek, required bool following})
```
Returns one of: `none`, `switchEpisode(path)`, `seek(seconds)`, `pause`,
`play`, `episodeOnly`.
- `following == false` → `none`.
- `host.episodePath != myEpisodePath` → `switchEpisode`.
- `!canSeek` → `episodeOnly` (chip text only; no time control).
- `host.paused && !myPaused` → `pause`; `!host.paused && myPaused` → `play`
  (only if the member did not pause themselves in the last 10 s — a local
  `userPausedAt` timestamp; the host's state wins after that).
- target = `host.playheadSeconds + (host.paused ? 0 : host.ageSeconds)`;
  `|myPlayhead - target| > 6` → `seek(target)`; else `none`.
Dead-band 6 s, poll 5 s: a member is at most ~11 s off in steady state and
never seeks twice for the same drift.

### 5.3 Wiring (`WatchPartyController` → `WatchAnimeController`)
- Every poll with a `host` block runs the policy; the controller invokes the
  watch page through a small `PartyFollowTarget` interface the watch
  controller implements: `openEpisodeByPath(path, anime?)` (in-place, no
  navigation, room stays mounted — the existing episode-select path with the
  route untouched), `seekTo(seconds)`, `pause()`, `play()`, `canSeek`.
- Seek/pause/play are `evaluateJavascript` on `document.querySelector('video')`.
- After `switchEpisode`, the first seek waits for the bridge's first
  `timeupdate` on the new player (up to 15 s), then applies the policy.
- Host-side switches are detected by the watch controller (episode changed
  while a party is mounted and I am the host) → next poll carries the new
  path immediately (out-of-cycle poll via the existing `pollNow`).

### 5.4 Fallback: embeds that cannot seek
`canSeek == false` (wrapped abyss-family embeds) → `episodeOnly`: the room
follows the host's episode but not time. Chip: "Following host · episode
only". Subtitle hint once per server: "This server can't sync time. Switch
server to sync." The chip returns to "Following host" when the member picks
a seekable server.

### 5.5 Failure handling
- Poll failure: existing reconnecting state; the engine holds its last mode.
- A seek that throws (embed swapped mid-call) is logged and retried next poll.
- Episode switch failure (detail fetch fails): AppNotice "Couldn't open the
  host's episode", member stays on their episode in Free watch until the
  next host switch, chip shows Free watch.

## 6. UI (existing theme only: Mulish, current dark palette)

### 6.1 Party page for members (new route `PARTY_ROOM`)
Joined members no longer land on the full watch page. They get a dedicated
**party page** with exactly two things: the video player and the watch-party
room. No episode list, no comments shelf, no downloads drawer, no up-next,
no server picker beyond the player's own chrome.

- Route `/party-room`, same argument list as `WATCH_ANIME`
  (`[SmallAnimeDetail, Anime, episodeTargetId, partyId, WatchParty]`) and
  the same `WatchAnimeBinding`, so `WatchAnimeController` (player, servers,
  progress bridge, follow target) is reused unchanged; only the view differs.
  `openWatchParty` routes **members** here; the **host** stays on the full
  watch page (they need the episode picker to move the room).
- Portrait layout (phone): player (16:9) → presence strip + mode chip row →
  chat list (expanded) → composer. Tablet (NavigationRail shell): player and
  presence on the left ~60 %, chat column on the right. Landscape /
  fullscreen: player fills the screen; the existing chat overlay provides
  the composer; messages are shown by the credits overlay (§6.2).
- Back / system back: the existing leave-party confirm; leaving pops to
  wherever the member came from. There is no "open full episode page" —
  a member who wants to browse leaves the party (YAGNI; revisit if asked).
- Wakelock, FLAG_SECURE, orientation policy: identical to the watch page
  (same controller lifecycle hooks).

### 6.2 Credits-style chat overlay (`PartyCreditsOverlay`)
Chat messages float up the **right edge of the video** like film end
credits, without ever touching the player's UI.

- Placement: a `Positioned` layer over the player surface, right-aligned,
  width 42 % of the player (min 140 dp, max 320 dp), inset 12 dp from the
  right and bottom edges, top inset equal to the player chrome's top bar so
  lines never pass under the back arrow / title.
- Behaviour: each new message (user or system) spawns one line at the
  bottom edge and rises to the top over **9 s** with a gentle ease-out
  start, fully opaque until 80 % of the way, then fades out. At most **6**
  lines on screen; a burst beyond that drops the oldest (chat panel still
  has them). Lines are `IgnorePointer` — taps go straight through to the
  player chrome, which stays fully interactive.
- Typography: Mulish 12 sp, white at 92 % with a 1 dp dark shadow (readable
  over bright frames), name in semibold accent, body regular, one line
  clamp of two visual lines with ellipsis. System lines at 70 % white,
  italic. VIP badge is the existing tiny badge, no extra colour.
- Motion budget: this is the single animated element of the view. Each
  line owns one `AnimationController` (transform + opacity only, wrapped in
  `RepaintBoundary`), disposed on completion. `MediaQuery.disableAnimations`
  (reduced motion) → no scrolling: the last three lines stack at the
  bottom-right and fade after 5 s.
- Toggle: a "credits" icon in the mode chip row turns the overlay off/on;
  persisted per install (`GetStorage` key `partyCreditsOverlay`, default
  on). Shown in both orientations; in portrait it rides on the 16:9 player,
  in landscape/fullscreen on the full frame. When off in landscape, the
  existing overlay's message list is used instead; when on, that list is
  hidden so messages render once.
- Never affects layout: the overlay is absolutely positioned; it does not
  reserve space, push chrome, or change the player size.

### 6.3 Room chrome (both pages)
- Room header chip: `Following host` (accent), `Free watch` (neutral),
  `Following host · episode only` (accent, dimmed). Tap toggles Following ↔
  Free watch; episode-only cannot be toggled to time-follow (it explains why).
- System lines: "Kamal moved to Ep 5" (server), "You stopped following the
  host" / "Following the host again" (local, not sent).
- Host hint under the presence strip, once per party: "Members follow your
  episode and time."
- Non-VIP host: episode list rows and Up-next get a lock overlay + the Go
  VIP prompt while a party is mounted.
- Join opt-in dialog per §2.3.

## 7. VIP perks (updated)
Host cap 25 → 100 (existing), VIP-hosted parties sorted first (existing),
VIP badge (existing), **episode control while hosting**, **ad-free joining**.

## 8. Testing
- Unit (Dart): `PartyFollowPolicy` decision table (each branch, dead-band
  edges, age compensation, user-pause grace, canSeek false, following
  false); `PartyPasses`; `HostState` parsing incl. absence (old backend);
  join gate: VIP/ads-off bypass, dismiss aborts, reward grants, null grants.
- PHP (curl matrix): host poll stores state; non-host poll ignores host
  fields; episode change by VIP host updates row + system line + nudge; by
  non-VIP host → 403; `host` block present for members; old-shape poll still
  200.
- Widget: party page renders player + room only (no episode list /
  comments finders); credits overlay caps at 6 lines, taps pass through
  (`IgnorePointer`), reduced-motion path renders static lines, controllers
  disposed (no pending timers after pump).
- Device: host on the phone, follower on the emulator: switch episode →
  emulator follows within ~2 s (nudge) and seeks within one poll; pause/play
  tracking; Free-watch toggle; episode-only chip on an abyss server; join ad
  dialog for a free account; locked picker for a non-VIP host.

## 9. Rollout
1. Backend: `ALTER TABLE` (additive), deploy `party.php` — old clients see
   only the extra `host` block, which they ignore.
2. App 14.10.05: no new flag; `watchPartyEnabled` still governs the feature.
   Members' join path switches to the party page in the same release.
3. Watch the poll rate in the nginx log (followers 3× more frequent) for a
   day; the party list cache is untouched.

Open items carried forward: plain-uid auth (host actions spoofable);
`minSupportedVersionCode` untouched.
