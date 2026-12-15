# Watch Party — Design Spec

**Date:** 2026-08-31
**Status:** Approved design, pre-implementation
**Feature:** Live watch-party rooms with realtime chat, discoverable from a home-screen card shelf.

## 1. Summary and goals

A signed-in user can start a **watch party** on any episode: a live room other users join to chat in realtime while everyone watches on their own player. Public parties are discoverable in a home-screen card shelf; private parties are joined by invite code. The host has full room authority (kick, ban). Chat feels near-instant via FCM push-to-sync nudges over a polling baseline.

**Sync level (decided):** room + live chat. Each member controls their own player; members see each other's playheads. No synchronized play/pause/seek — the third-party embeds in the WebView don't reliably accept external control, and fighting them is unmaintainable.

**Non-goals:** synced playback, chat history after a party ends, parties on offline/downloaded playback, any new realtime infrastructure (no websockets, no Firestore).

## 2. Backend (PHP + MySQL on the existing VPS)

New `party.php` alongside the existing API, using the **same Firebase-uid auth scheme as the comment endpoints** (verify the exact mechanism against `comment_service.dart`'s requests during implementation — do not invent a new one).

### 2.1 Tables

```sql
watchParties(
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  hostUid VARCHAR(64) NOT NULL,
  title VARCHAR(80) NOT NULL,
  animeTitle VARCHAR(255) NOT NULL,
  detailUrl VARCHAR(500) NOT NULL,      -- normalized relative, per the detailUrl trap
  episodePath VARCHAR(500) NOT NULL,
  posterUrl VARCHAR(500) NOT NULL,      -- denormalized for the home card
  visibility ENUM('public','private') NOT NULL DEFAULT 'public',
  inviteCode CHAR(6) NULL,              -- private only; UNIQUE index; A-Z0-9, no 0/O/1/I
  status ENUM('live','ended') NOT NULL DEFAULT 'live',
  memberCap SMALLINT NOT NULL,          -- 25 free host, 100 VIP host
  createdAt DATETIME NOT NULL,
  lastActiveAt DATETIME NOT NULL,
  lastNudgeAt DATETIME(3) NULL,         -- FCM nudge coalescing
  endedAt DATETIME NULL,
  INDEX (status, visibility, lastActiveAt)
)

watchPartyMembers(
  partyId INT UNSIGNED NOT NULL,
  uid VARCHAR(64) NOT NULL,
  displayName VARCHAR(100) NOT NULL,    -- denormalized at join, like comments
  photoUrl VARCHAR(500) NULL,
  isVip TINYINT(1) NOT NULL DEFAULT 0,  -- server-derived (proUntil >= CURDATE())
  joinedAt DATETIME NOT NULL,
  lastSeenAt DATETIME NOT NULL,         -- heartbeat; presence = within 30s
  playheadSeconds INT NULL,
  PRIMARY KEY (partyId, uid)
)

watchPartyMessages(
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  partyId INT UNSIGNED NOT NULL,
  uid VARCHAR(64) NOT NULL,
  displayName VARCHAR(100) NOT NULL,
  photoUrl VARCHAR(500) NULL,
  isVip TINYINT(1) NOT NULL DEFAULT 0,
  kind ENUM('user','system') NOT NULL DEFAULT 'user',  -- system = "X joined/left/was kicked"
  body VARCHAR(500) NOT NULL,
  createdAt DATETIME NOT NULL,
  INDEX (partyId, id)
)

watchPartyBans(
  partyId INT UNSIGNED NOT NULL,
  uid VARCHAR(64) NOT NULL,
  bannedAt DATETIME NOT NULL,
  PRIMARY KEY (partyId, uid)
)
```

### 2.2 Endpoints (`party.php?action=…`)

| Action | Who | Behavior |
|---|---|---|
| `create` | any signed-in | Creates the party, joins the host, returns party (with inviteCode when private). Caps: 3 parties created per uid per day; one live hosted party at a time. |
| `list` | any | Public live parties with member counts, VIP-hosted first, then by member count. Server-side cached ~30s (same pattern as `/trending`). |
| `join` | any | Joins by partyId (public only). Rejects when banned, full, or ended. Emits a system message. |
| `joinByCode` | any | Joins by inviteCode (works for private). Same rejections. |
| `leave` | member | Removes membership, emits system message. Host leaving ends the party. |
| `end` | host | Marks ended, nudges topic with `kind=ended`. |
| `message` | member | Inserts a chat row. Limits: 1 per 2s per uid, body ≤ 500 chars. Triggers nudge. |
| `poll` | member | **The workhorse.** Up: heartbeat + playheadSeconds. Down: messages after `afterId`, member list with playheads, party status, and `youWereRemoved` when kicked/banned. One request does everything. |
| `kick` | host | Removes member (can rejoin). System message + nudge `kind=membership`. |
| `ban` | host | Kick + `watchPartyBans` row (cannot rejoin). |
| `report` | member | Reports a message/user into the existing moderation flow. |

All authority checks are server-side against the caller's uid (`hostUid` for end/kick/ban). Never trust client-declared roles.

### 2.3 Lifecycle (no new cron)

Lazy expiry on the `list` and `poll` paths: a `live` party whose newest `lastSeenAt` is older than 10 minutes is flipped to `ended`. Message rows of parties ended more than 7 days ago are pruned opportunistically on the same path (bounded `LIMIT` delete per request). **`corn.php` is not touched** (see the deploy-trap memory).

### 2.4 FCM push-to-sync (accelerator, not transport)

- Topic per party: `party_<id>`. Clients subscribe on join, unsubscribe on leave/kick/end — same topic mechanism as the per-anime notification topics.
- On new message / membership change / end, the server sends **one data-only FCM message** `{partyId, kind}` — no chat content in the payload, nothing rendered from it.
- Coalescing: at most one nudge per second per party (`lastNudgeAt` check), so bursts collapse.
- Clients receiving a nudge run their normal `poll` immediately. MySQL stays the single source of truth; a dropped push costs at most one baseline interval of latency.

## 3. Client (Flutter, GetX module)

### 3.1 Feature flag

`ServerConfig.watchPartyEnabled` (default **false** when absent) gates every entry point, so the app can ship before the backend and the feature lights up from Firestore `appConfig` — same pattern as `secureScreen`/`showAds`.

### 3.2 Module layout

```
lib/app/modules/watch-party/
  bindings/    # fenix: true, like every other module
  controllers/ # WatchPartyListController (shelf + list), WatchPartyController (room)
  views/       # party shelf card, create sheet, room chat panel/overlay
lib/app/data/watch_party_service.dart   # dio calls to party.php; models
```

### 3.3 Polling loop (in `WatchPartyController`)

- Baseline `poll` every **15s** while in the room; an FCM nudge triggers an immediate poll (min 1s between polls).
- If topic subscription fails (FCM unavailable), fall back to a **5s** baseline.
- The loop exists only while the room is open; leaving the watch page (confirm dialog) calls `leave` and stops it. No background polling, ever.
- Playhead comes from the existing `onProgressUpdate` WebView bridge.
- Poll-state merging (append-after-id, presence from `lastSeenAt`, pending-message reconciliation, `youWereRemoved` handling) is **pure logic in its own file** for unit testing.

### 3.4 UI (existing theme only: Mulish, current dark palette, `Theme.of(context)` colors)

**Home shelf** — horizontal cards like the Best-of shelves: poster with gradient scrim (`memCacheWidth` downsampled), LIVE badge (pulsing dot; static under reduced-motion), party name (2-line ellipsis), anime title, overlapping avatar stack ("+12"), host VIP badge. Header carries **"Join with code"**. Empty state = "Start a party" card; loading = full-height shimmer (no layout jump). Cards ripple; targets ≥ 44px.

**Create sheet** — bottom sheet: episode (defaults from context, else picker from list/history), prefilled party name, Public/Private segmented toggle with one-line explanations; private shows the invite code with copy + share. Create button disables with spinner during the request. Errors via `AppNotice` (never `Get.snackbar`).

**Party room** — the existing `WatchAnimeView` plus:
- Portrait: chat below the player (replacing the comments area while partying). Reversed `ListView`, `ValueKey(message.id)`; sticks to bottom only when already there; otherwise a "new messages" chip.
- Landscape/fullscreen: toggleable translucent overlay (right side) with a scrim keeping text ≥ 4.5:1 over video; never covers core player controls; input rises above the keyboard.
- Presence strip: avatar row with playhead chips ("12:40"), crown on host.
- Messages: avatar, name + VIP badge, body; system lines muted. Long-press → bottom sheet: report, block-for-me, and (host) kick / ban in red with confirm.
- Send: optimistic append in a dimmed pending state until acked; cooldown ring on the send button surfaces the 2s limit before the server has to. Char counter only near the 500 cap.
- "Reconnecting…" pill when polls fail; FCM fallback is invisible.
- Micro-animations 150–300ms, transform/opacity only; icon buttons get semantics labels; no emoji as icons.

### 3.5 Safety (Play UGC policy — load-bearing)

Report message, block user (existing global block list filters chat client-side), host kick/ban. All present before the feature flag ever turns on in production.

## 4. VIP perks

Host cap 25 → 100, VIP-hosted parties sorted first in `list`, VIP badge in chat (existing badge).

## 5. Testing

- **Unit (Dart):** poll-merge logic (after-id append, presence derivation, pending reconciliation, removal handling), invite-code format validation, party/message model parsing, send-cooldown state, feature-flag parsing default.
- **PHP:** same discipline as `/trending` — deploy behind a dry-run/curl check before the app points at it; SFTP/MSYS deploy traps apply (see memory).
- **Device pass:** join/chat/kick/ban flows on the phone and the tablet (NavigationRail shell), portrait chat + landscape overlay, keyboard behavior.

## 6. Rollout order

1. SQL tables + `party.php` deployed and curl-verified on the VPS.
2. FCM nudge send path verified against a test topic.
3. App release ships with `watchPartyEnabled` absent (off).
4. Flip `watchPartyEnabled: true` in Firestore `appConfig` once both sides are live.
