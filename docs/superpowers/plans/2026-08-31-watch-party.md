# Watch Party Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Live watch-party rooms (public/private) with polling+FCM-nudge chat, host kick/ban, and a home-screen shelf, feature-flagged via `appConfig.watchPartyEnabled`.

**Architecture:** MySQL tables + one `party.php` endpoint file on the existing VPS (same auth as the comment endpoints); the app polls a combined `poll` action every 15s and an FCM data-only topic nudge (`party_<id>`) triggers immediate polls. The room UI lives inside the existing `WatchAnimeView`; discovery is a home shelf styled like the Best-of shelves.

**Tech Stack:** Flutter/GetX/dio (existing), PHP/PDO/MySQL (existing backend), FCM topics (existing `NotificationService` mechanism).

**Spec:** `docs/superpowers/specs/2026-08-31-watch-party-design.md` — read it first; it carries the decided trade-offs (no synced playback, PHP over Firestore, push-to-sync rationale, UI rules).

## Global Constraints

- Feature flag: `ServerConfig.watchPartyEnabled`, **absent → false** (spec §3.1). No entry point renders when false.
- All host authority (end/kick/ban) checked server-side against caller uid == `hostUid` (spec §2.2).
- Chat body ≤ 500 chars; 1 message per 2s per uid; 3 parties created/uid/day; one live hosted party per uid (spec §2.2).
- Presence = `lastSeenAt` within 30s; party auto-ends after 10 min without any heartbeat (spec §2.3). `corn.php` must NOT be touched.
- Invite codes: 6 chars, alphabet `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (no 0/O/1/I).
- Caps: host free 25 members, VIP 100. VIP-hosted parties sort first in `list`.
- FCM nudges are **data-only**, `{partyId, kind}` with kind ∈ `chat|membership|ended`, coalesced to ≥1s per party. Chat content is never rendered from a push payload.
- UI: existing theme only (Mulish, `Theme.of(context)`), `AppNotice` for errors (never `Get.snackbar` — it does not render and breaks `Get.back()`), `memCacheWidth` on all poster images, reversed chat list with `ValueKey(message.id)`, animations 150–300ms transform/opacity only, no emoji as icons.
- Every commit: `flutter analyze` adds **no new issues** in touched files; full `flutter test` passes (300+ baseline).
- Backend deploy: SSH to the VPS (`.69`, NOT `.68`); SFTP is broken — use `ssh cat > file` uploads; MSYS path mangling: prefix remote paths with `MSYS_NO_PATHCONV=1` (see memory notes `backend-topology`, `trending-best-week-month`).

---

### Task 1: Party models + `watchPartyEnabled` flag

**Files:**
- Create: `lib/app/model/watch_party.dart`
- Modify: `lib/app/model/server_config.dart` (add `watchPartyEnabled`)
- Test: `test/watch_party_model_test.dart`, extend `test/server_config_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces (later tasks rely on these exact names):
  - `class WatchParty { int id; String hostUid; String title; String animeTitle; String detailUrl; String episodePath; String posterUrl; bool isPrivate; String? inviteCode; bool live; int memberCap; int memberCount; List<String> memberAvatars; bool hostIsVip; factory WatchParty.fromJson(Map<String, dynamic>); }`
  - `class PartyMember { String uid; String displayName; String? photoUrl; bool isVip; bool isHost; int? playheadSeconds; int lastSeenAgoSeconds; factory PartyMember.fromJson; }`
  - `class PartyMessage { int id; String uid; String displayName; String? photoUrl; bool isVip; String kind; String body; bool pending; factory PartyMessage.fromJson; PartyMessage copyWith({int? id, bool? pending}); }` (`kind` is `'user'` or `'system'`)
  - `class PartyPollResponse { String status; bool youWereRemoved; List<PartyMember> members; List<PartyMessage> messages; factory PartyPollResponse.fromJson; }`
  - `ServerConfig.watchPartyEnabled` (bool, default false)

- [ ] **Step 1: Write the failing tests**

```dart
// test/watch_party_model_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/model/watch_party.dart';

void main() {
  test('WatchParty.fromJson parses a full row and tolerates absences', () {
    final p = WatchParty.fromJson({
      'id': 7, 'hostUid': 'u1', 'title': 'Naruto night',
      'animeTitle': 'Naruto', 'detailUrl': '/anime/naruto',
      'episodePath': '/watch/naruto-12', 'posterUrl': 'https://x/p.jpg',
      'visibility': 'private', 'inviteCode': 'ABC234',
      'status': 'live', 'memberCap': 25, 'memberCount': 3,
      'memberAvatars': ['https://x/a.jpg'], 'hostIsVip': true,
    });
    expect(p.id, 7);
    expect(p.isPrivate, isTrue);
    expect(p.inviteCode, 'ABC234');
    expect(p.live, isTrue);
    expect(p.memberAvatars, hasLength(1));

    final bare = WatchParty.fromJson({'id': 1});
    expect(bare.isPrivate, isFalse);   // default public
    expect(bare.live, isTrue);         // default live
    expect(bare.memberCap, 25);
    expect(bare.memberAvatars, isEmpty);
  });

  test('PartyMessage kind defaults to user; copyWith flips pending', () {
    final m = PartyMessage.fromJson(
        {'id': 3, 'uid': 'u', 'displayName': 'A', 'body': 'hi'});
    expect(m.kind, 'user');
    expect(m.pending, isFalse);
    expect(m.copyWith(pending: true).pending, isTrue);
  });

  test('PartyPollResponse parses status, removal flag, and lists', () {
    final r = PartyPollResponse.fromJson({
      'status': 'live',
      'youWereRemoved': false,
      'members': [
        {'uid': 'u1', 'displayName': 'A', 'isHost': true,
         'playheadSeconds': 760, 'lastSeenAgoSeconds': 4}
      ],
      'messages': [
        {'id': 9, 'uid': 'u1', 'displayName': 'A', 'body': 'yo'}
      ],
    });
    expect(r.status, 'live');
    expect(r.members.single.isHost, isTrue);
    expect(r.messages.single.id, 9);
    final empty = PartyPollResponse.fromJson({});
    expect(empty.status, 'live');
    expect(empty.members, isEmpty);
  });
}
```

```dart
// append to test/server_config_test.dart inside main()
group('ServerConfig.watchPartyEnabled', () {
  test('defaults to false when absent', () {
    expect(ServerConfig.fromJson({}).watchPartyEnabled, isFalse);
  });
  test('true in the document turns the feature on', () {
    expect(ServerConfig.fromJson({'watchPartyEnabled': true}).watchPartyEnabled,
        isTrue);
  });
});
```

- [ ] **Step 2: Run tests, verify they fail** — `flutter test test/watch_party_model_test.dart test/server_config_test.dart`; expected: compile errors ("watch_party.dart not found", "watchPartyEnabled not defined").

- [ ] **Step 3: Implement** — `lib/app/model/watch_party.dart` with the four classes above; mirror the null-tolerant `?? default` parsing style of `ServerConfig.fromJson` and `AnimeComment` (`lib/app/data/comment_service.dart`). In `server_config.dart` add `watchPartyEnabled` exactly like `secureScreen` was added (field, constructor default `false`, `fromJson` `json['watchPartyEnabled'] ?? false`, `toJson` entry).

- [ ] **Step 4: Run the two test files; expected PASS. Run full `flutter test`; all pass.**

- [ ] **Step 5: Commit** — `git add lib/app/model/watch_party.dart lib/app/model/server_config.dart test/watch_party_model_test.dart test/server_config_test.dart && git commit -m "feat(watch-party): models and watchPartyEnabled flag"`

---

### Task 2: Pure room-state merge logic

**Files:**
- Create: `lib/app/data/watch_party_room_state.dart`
- Test: `test/watch_party_room_state_test.dart`

**Interfaces:**
- Consumes: `PartyMessage`, `PartyMember`, `PartyPollResponse` from Task 1.
- Produces:
  - `const int kPartyPresenceWindowSeconds = 30;`
  - `class PartyRoomState { final List<PartyMessage> messages; final List<PartyMember> members; final bool ended; final bool removed; const PartyRoomState({this.messages = const [], this.members = const [], this.ended = false, this.removed = false}); int get lastMessageId; List<PartyMember> get onlineMembers; PartyRoomState mergePoll(PartyPollResponse r); PartyRoomState withPending(PartyMessage m); }`
  - Merge rules (the tests below are the contract): server messages are appended in id order after existing acked ones; duplicates by id are dropped; a pending message whose `body` and `uid` match an incoming server message is replaced by the server row (ack); `onlineMembers` filters `lastSeenAgoSeconds <= 30`; `ended`/`removed` latch true from `status == 'ended'` / `youWereRemoved`.

- [ ] **Step 1: Write the failing tests**

```dart
// test/watch_party_room_state_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/data/watch_party_room_state.dart';
import 'package:suge_anime/app/model/watch_party.dart';

PartyMessage msg(int id, {String uid = 'u1', String body = 'hi'}) =>
    PartyMessage.fromJson(
        {'id': id, 'uid': uid, 'displayName': 'A', 'body': body});

void main() {
  test('appends new messages after existing ones, dropping duplicate ids', () {
    final s = const PartyRoomState().mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(1), msgJson(2)]
    }));
    final s2 = s.mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(2), msgJson(3)]
    }));
    expect(s2.messages.map((m) => m.id), [1, 2, 3]);
    expect(s2.lastMessageId, 3);
  });

  test('acks a pending message when the server row arrives', () {
    final pending =
        msg(-1, uid: 'me', body: 'mine').copyWith(pending: true);
    final s = const PartyRoomState().withPending(pending);
    expect(s.messages.single.pending, isTrue);
    final s2 = s.mergePoll(PartyPollResponse.fromJson({
      'messages': [
        {'id': 5, 'uid': 'me', 'displayName': 'Me', 'body': 'mine'}
      ]
    }));
    expect(s2.messages.single.id, 5);
    expect(s2.messages.single.pending, isFalse);
  });

  test('onlineMembers filters by the 30s presence window', () {
    final s = const PartyRoomState().mergePoll(PartyPollResponse.fromJson({
      'members': [
        {'uid': 'a', 'displayName': 'A', 'lastSeenAgoSeconds': 3},
        {'uid': 'b', 'displayName': 'B', 'lastSeenAgoSeconds': 95},
      ]
    }));
    expect(s.members, hasLength(2));
    expect(s.onlineMembers.map((m) => m.uid), ['a']);
  });

  test('ended and removed latch true and stay true', () {
    final s = const PartyRoomState()
        .mergePoll(PartyPollResponse.fromJson({'status': 'ended'}));
    expect(s.ended, isTrue);
    final s2 = s.mergePoll(PartyPollResponse.fromJson({'status': 'live'}));
    expect(s2.ended, isTrue, reason: 'an ended party never revives locally');
    final r = const PartyRoomState()
        .mergePoll(PartyPollResponse.fromJson({'youWereRemoved': true}));
    expect(r.removed, isTrue);
  });
}

Map<String, dynamic> msgJson(int id) =>
    {'id': id, 'uid': 'u1', 'displayName': 'A', 'body': 'hi'};
```

- [ ] **Step 2: Run** `flutter test test/watch_party_room_state_test.dart` — expected: compile failure (file missing).

- [ ] **Step 3: Implement `watch_party_room_state.dart`** — immutable class per the interface; `mergePoll` builds `acked = messages.where((m) => !m.pending)`, drops incoming ids already present, acks pendings by `(uid, body)` match, sorts appended servers rows by id; keep it < 100 lines, pure Dart, no imports beyond the model.

- [ ] **Step 4: Run the test file; expected PASS. Full suite passes.**

- [ ] **Step 5: Commit** — `git commit -m "feat(watch-party): pure room-state merge with presence and ack rules"`

---

### Task 3: Invite-code + send-cooldown pure helpers

**Files:**
- Create: `lib/app/utils/watch_party_rules.dart`
- Test: `test/watch_party_rules_test.dart`

**Interfaces:**
- Produces:
  - `const String kInviteCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';`
  - `String? normalizeInviteCode(String raw)` — trims, uppercases, maps `0→O`? **No**: returns null unless the result is exactly 6 chars all from the alphabet (no forgiving mapping — the alphabet excludes ambiguous glyphs precisely so users can't mistype them).
  - `bool canSendMessage({required int nowMs, required int? lastSentMs})` — true when `lastSentMs == null || nowMs - lastSentMs >= 2000`.
  - `int sendCooldownRemainingMs({required int nowMs, required int? lastSentMs})` — 0 when allowed.

- [ ] **Step 1: Write the failing tests**

```dart
// test/watch_party_rules_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/utils/watch_party_rules.dart';

void main() {
  test('normalizeInviteCode accepts a valid code in any case/whitespace', () {
    expect(normalizeInviteCode(' abc234 '), 'ABC234');
  });
  test('normalizeInviteCode rejects wrong length and excluded glyphs', () {
    expect(normalizeInviteCode('ABC23'), isNull);
    expect(normalizeInviteCode('ABC2340'), isNull);
    expect(normalizeInviteCode('ABC10I'), isNull); // 0,1,I not in alphabet
  });
  test('canSendMessage enforces the 2s cooldown', () {
    expect(canSendMessage(nowMs: 5000, lastSentMs: null), isTrue);
    expect(canSendMessage(nowMs: 5000, lastSentMs: 3500), isFalse);
    expect(canSendMessage(nowMs: 5500, lastSentMs: 3500), isTrue);
    expect(sendCooldownRemainingMs(nowMs: 5000, lastSentMs: 3500), 500);
    expect(sendCooldownRemainingMs(nowMs: 6000, lastSentMs: 3500), 0);
  });
}
```

- [ ] **Step 2: Run; expected compile failure.**
- [ ] **Step 3: Implement the three functions + constant (pure, no imports).**
- [ ] **Step 4: Run; PASS. Full suite passes.**
- [ ] **Step 5: Commit** — `git commit -m "feat(watch-party): invite-code and send-cooldown rules"`

---

### Task 4: Backend — schema + party.php core actions

**Files (VPS, via SSH — see Global Constraints for the transfer discipline):**
- Create on server: `party.php` next to the existing API endpoints; `watch_party_schema.sql` kept locally in `docs/superpowers/plans/assets/` for the record.

**Interfaces:**
- Consumes: the existing backend's DB config include and Firebase-uid auth helper. **Step 1 discovers their exact names** — everything below calls them `require_config()`/`require_uid()` as stand-ins and MUST be adapted to what step 1 finds (this is the only permitted adaptation; the SQL, action names, JSON field names, and validation rules are fixed by the spec and Task 1's parsers).
- Produces: HTTP actions `create,list,join,joinByCode,leave,end` returning the JSON shapes Task 1's `fromJson` parsers read (field names exactly as in Task 1 tests).

- [ ] **Step 1: Read the existing comment endpoint + settings include over SSH** (`ssh` the VPS, `cat` the comments PHP file and its config include). Record: DB handle creation, uid verification, VIP derivation (`proUntil >= CURDATE()`), and JSON response envelope. Mirror all four.

- [ ] **Step 2: Create the tables** — run the DDL from spec §2.1 verbatim (all four tables) via `mysql` on the VPS. Verify: `SHOW TABLES LIKE 'watchParty%'` lists 4.

- [ ] **Step 3: Write `party.php` core** (structure; adapt the two helper names per step 1):

```php
<?php
// party.php — watch party rooms. Auth + DB come from the same includes the
// comment endpoints use (discovered in Task 4 step 1).
require_config();            // -> $pdo (PDO, exceptions on)
$uid = require_uid();        // verified Firebase uid or 401 exit
$action = $_GET['action'] ?? '';
$now = date('Y-m-d H:i:s');

const CAP_FREE = 25; const CAP_VIP = 100;
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

function out($data) { header('Content-Type: application/json'); echo json_encode($data); exit; }
function fail($code, $msg) { http_response_code($code); out(['error' => $msg]); }

function lazy_expire($pdo) {           // spec §2.3 — no cron
  $pdo->exec("UPDATE watchParties p SET p.status='ended', p.endedAt=NOW()
    WHERE p.status='live' AND NOT EXISTS (SELECT 1 FROM watchPartyMembers m
      WHERE m.partyId=p.id AND m.lastSeenAt > NOW() - INTERVAL 10 MINUTE)");
  $pdo->exec("DELETE FROM watchPartyMessages WHERE partyId IN
      (SELECT id FROM watchParties WHERE status='ended' AND endedAt < NOW() - INTERVAL 7 DAY)
      LIMIT 500");
}

function party_row($pdo, $id) {
  $s = $pdo->prepare("SELECT p.*, (SELECT COUNT(*) FROM watchPartyMembers m
      WHERE m.partyId=p.id AND m.lastSeenAt > NOW() - INTERVAL 30 SECOND) memberCount
      FROM watchParties p WHERE p.id=?");
  $s->execute([$id]); return $s->fetch(PDO::FETCH_ASSOC);
}

function party_json($pdo, $r, $withCode) {
  $av = $pdo->prepare("SELECT photoUrl FROM watchPartyMembers WHERE partyId=?
      AND photoUrl IS NOT NULL ORDER BY joinedAt LIMIT 3");
  $av->execute([$r['id']]);
  return ['id'=>(int)$r['id'], 'hostUid'=>$r['hostUid'], 'title'=>$r['title'],
    'animeTitle'=>$r['animeTitle'], 'detailUrl'=>$r['detailUrl'],
    'episodePath'=>$r['episodePath'], 'posterUrl'=>$r['posterUrl'],
    'visibility'=>$r['visibility'],
    'inviteCode'=>$withCode ? $r['inviteCode'] : null,
    'status'=>$r['status'], 'memberCap'=>(int)$r['memberCap'],
    'memberCount'=>(int)$r['memberCount'],
    'memberAvatars'=>$av->fetchAll(PDO::FETCH_COLUMN),
    'hostIsVip'=>is_host_vip($pdo, $r['hostUid'])];
}
```

`create`: validate `title` (1–80 chars after trim), `animeTitle/detailUrl/episodePath/posterUrl` non-empty, `visibility` ∈ public|private; reject when the uid already hosts a live party (`SELECT 1 FROM watchParties WHERE hostUid=? AND status='live'`) or created ≥3 today (`createdAt >= CURDATE()`); private → generate a code by drawing 6 chars from `CODE_ALPHABET` (retry on the UNIQUE collision); insert party (memberCap from caller's VIP status) + host membership row (denormalized displayName/photoUrl/isVip from the same source the comment endpoint uses); system message "«name» started the party"; return `party_json(..., withCode: true)`.

`list`: `lazy_expire`; public+live ordered `hostIsVip DESC, memberCount DESC` limit 20; 30s server cache in the same style the `/trending` endpoint caches (copy its mechanism — see memory `trending-best-week-month`); return `['parties' => [...]]` without invite codes.

`join` / `joinByCode`: resolve the party (by id and `visibility='public'`, or by normalized code); reject `status!='live'` ("ended"), banned uid ("banned"), memberCount ≥ memberCap ("full"); upsert membership (`ON DUPLICATE KEY UPDATE lastSeenAt=NOW()`); system message "«name» joined"; return `party_json` (code included only for the host).

`leave`: delete membership, system message "«name» left"; if `uid == hostUid` also end the party. `end`: host-only (`fail(403,'not host')` otherwise), set ended, system message "party ended".

- [ ] **Step 4: Deploy + curl-verify.** Upload via `ssh cat > party.php`. Then from the dev machine, with a real Firebase token/uid the way the app sends it: `create` (public) → `list` shows it with `memberCount:1`; `create` again → error (one live party); `end` → `list` empty; `create` private → code matches `^[A-HJ-NP-Z2-9]{6}$`; `joinByCode` from a second uid → `memberCount:2`. Record each curl + response in the task log.

- [ ] **Step 5: Commit the local SQL/asset copy** — `git add docs/superpowers/plans/assets/watch_party_schema.sql && git commit -m "feat(watch-party): backend schema and core actions (deployed)"`

---

### Task 5: Backend — poll, message, moderation, FCM nudge

**Files (VPS):** extend `party.php`.

**Interfaces:**
- Produces: actions `poll,message,kick,ban,report`; FCM data-only topic sends. `poll` response is exactly Task 1's `PartyPollResponse.fromJson` shape: `{status, youWereRemoved, members:[{uid,displayName,photoUrl,isVip,isHost,playheadSeconds,lastSeenAgoSeconds}], messages:[{id,uid,displayName,photoUrl,isVip,kind,body}]}`.

- [ ] **Step 1: Discover the existing FCM send helper** on the server (the per-anime notification sends — see memory `hindianime-2026-07-fixes`). Reuse it for topic `party_<id>` with a **data-only** payload `['partyId'=>$id,'kind'=>$kind]`.

- [ ] **Step 2: Implement.**

```php
function nudge($pdo, $partyId, $kind) {   // coalesced, spec §2.4
  $u = $pdo->prepare("UPDATE watchParties SET lastNudgeAt=NOW(3)
      WHERE id=? AND (lastNudgeAt IS NULL OR lastNudgeAt < NOW(3) - INTERVAL 1 SECOND)");
  $u->execute([$partyId]);
  if ($u->rowCount() > 0) fcm_send_topic("party_$partyId",
      ['partyId'=>(string)$partyId, 'kind'=>$kind]);   // data-only
}
```

`message`: member-only; body trim, reject empty or > 500; rate limit — reject when the uid's newest message in this party is < 2s old (`fail(429,'slow down')`); insert with denormalized author fields; `nudge($pdo,$id,'chat')`.

`poll`: member check — if no membership row or a ban row exists, return `{status, youWereRemoved: true, members: [], messages: []}`; otherwise update `lastSeenAt=NOW()` and `playheadSeconds` (int cast, when sent); `lazy_expire` at most once per poll; return messages `WHERE partyId=? AND id > :afterId ORDER BY id LIMIT 100` and members with `TIMESTAMPDIFF(SECOND, lastSeenAt, NOW()) AS lastSeenAgoSeconds` (age pattern, timezone-proof like `ageSeconds` in comments), `isHost` computed against `hostUid`.

`kick`: host-only; delete membership, system message "«name» was removed", `nudge(...,'membership')`. `ban`: `kick` + `INSERT IGNORE INTO watchPartyBans`. `report`: insert into the existing moderation/report table the comment endpoints use (discovered in Task 4 step 1) with the message id/uid and party context. `end` (from Task 4) also gains `nudge(...,'ended')`.

- [ ] **Step 3: Curl-verify** with two uids: post a message from A → B's `poll?afterId=0` returns it once, and again with `afterId=<id>` returns none; a second message within 2s → 429; `kick` B as A → B's next poll has `youWereRemoved:true`; `ban` then `join` as B → "banned"; watch the FCM topic with a subscribed test device or the FCM console to see the data nudge arrive.

- [ ] **Step 4: Update memory** — extend the `watch-party-plan` memory file with the deployed endpoint URL, helper names found in discovery, and any deploy traps hit.

---

### Task 6: WatchPartyService (dio client) + FCM nudge routing

**Files:**
- Create: `lib/app/data/watch_party_service.dart`
- Modify: `lib/app/data/notification_service_provider.dart` (route `party_*` data messages)
- Test: `test/watch_party_nudge_routing_test.dart`

**Interfaces:**
- Consumes: Task 1 models; the dio/auth/base-url pattern from `lib/app/data/comment_service.dart` (mirror it exactly — same server, same headers).
- Produces:
  - `class WatchPartyService extends GetxService { Future<List<WatchParty>> listParties(); Future<WatchParty> createParty({required String title, required String animeTitle, required String detailUrl, required String episodePath, required String posterUrl, required bool isPrivate}); Future<WatchParty> joinParty(int id); Future<WatchParty> joinByCode(String code); Future<void> leaveParty(int id); Future<void> endParty(int id); Future<void> sendMessage(int id, String body); Future<PartyPollResponse> poll(int id, {required int afterId, int? playheadSeconds}); Future<void> kick(int id, String uid); Future<void> ban(int id, String uid); Future<void> report(int id, {int? messageId, String? uid}); }`
  - Pure: `int? partyIdFromNudge(Map<String, dynamic> data)` — returns the id when `data['partyId']` parses and `data['kind']` is present, else null. Lives in `watch_party_service.dart`, top-level.
  - `NotificationService` gains `final void Function(int partyId, String kind)? onPartyNudge;` setter field; its FCM `onMessage` handler calls it for party nudges **before** any notification-display path (data-only messages must never surface UI).

- [ ] **Step 1: Failing test for the pure router**

```dart
// test/watch_party_nudge_routing_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/data/watch_party_service.dart';

void main() {
  test('partyIdFromNudge parses a party data message', () {
    expect(partyIdFromNudge({'partyId': '41', 'kind': 'chat'}), 41);
  });
  test('partyIdFromNudge rejects non-party payloads', () {
    expect(partyIdFromNudge({'title': 'New episode!'}), isNull);
    expect(partyIdFromNudge({'partyId': 'x', 'kind': 'chat'}), isNull);
    expect(partyIdFromNudge({'partyId': '41'}), isNull);
  });
}
```

- [ ] **Step 2: Run; compile failure. Step 3: implement service + router.** Service methods: thin dio wrappers, `action` as query param, POST bodies for mutations, mapping non-2xx to thrown `WatchPartyException(message)` (simple class in the same file; `429 → 'slow down'`, `'banned'/'full'/'ended'` passed through for the UI to word). Topic subscribe/unsubscribe reuses `NotificationService`'s existing per-anime topic methods with topic string `party_<id>`.
- [ ] **Step 4: Run tests; PASS. `flutter analyze` clean on touched files. Step 5: Commit** — `git commit -m "feat(watch-party): API client and FCM nudge routing"`

---

### Task 7: WatchPartyController — the room loop

**Files:**
- Create: `lib/app/modules/watch-party/controllers/watch_party_controller.dart`, `lib/app/modules/watch-party/bindings/watch_party_binding.dart`
- Test: `test/watch_party_loop_test.dart`

**Interfaces:**
- Consumes: `WatchPartyService`, `PartyRoomState` (Task 2), cooldown rules (Task 3), `partyIdFromNudge` wiring (Task 6).
- Produces (used by Task 9/10 UI):
  - `class WatchPartyController extends GetxController { final Rx<PartyRoomState> room; final RxBool sending; final RxBool reconnecting; final int partyId; final WatchParty party; bool get isHost; Future<void> send(String body); Future<void> kick(PartyMember m); Future<void> ban(PartyMember m); Future<void> reportMessage(PartyMessage m); Future<void> leave(); void onNudge(); }`
  - Pure, same file, for the test: `Duration nextPollDelay({required bool fcmHealthy}) => fcmHealthy ? const Duration(seconds: 15) : const Duration(seconds: 5);` and `bool shouldPollNow({required int nowMs, required int lastPollMs}) => nowMs - lastPollMs >= 1000;` (nudge floor).
  - Loop behavior: poll on a `Timer` at `nextPollDelay`; `onNudge()` polls immediately subject to `shouldPollNow`; every poll passes the current playhead (read from `GlobalSettingsProvider`'s progress state — find the exact field by reading `global_settings_provider.dart` at execution); 3 consecutive poll failures set `reconnecting=true`, first success clears it; `room.ended || room.removed` stops the timer and surfaces a dialog via the view. `send()`: optimistic `withPending`, ack via merge, failure removes the pending row and shows `AppNotice`. `onClose()` calls `leave()` (fire-and-forget), unsubscribes the topic, cancels the timer.

- [ ] **Step 1: Failing tests for the pure pacing functions** (`nextPollDelay` 15s/5s; `shouldPollNow` floor at 1000ms — three asserts each, same style as Task 3's test).
- [ ] **Step 2: Run; fail. Step 3: implement controller + binding (`fenix: true`).**
- [ ] **Step 4: Tests pass; analyze clean. Step 5: Commit** — `git commit -m "feat(watch-party): room controller with poll loop and nudge pacing"`

---

### Task 8: Home shelf + join-by-code + create sheet

**Files:**
- Create: `lib/app/modules/watch-party/controllers/watch_party_list_controller.dart`, `lib/app/modules/HiAnimeHome/views/home_party_shelf.dart`, `lib/app/modules/watch-party/views/create_party_sheet.dart`, `lib/app/modules/watch-party/views/join_by_code_sheet.dart`
- Modify: `lib/app/modules/HiAnimeHome/views/hi_anime_home_view.dart` (insert shelf), the HiAnimeHome binding (register list controller)

**Interfaces:**
- Consumes: `WatchPartyService.listParties/createParty/joinByCode`, `normalizeInviteCode` (Task 3), `ServerConfig.watchPartyEnabled`.
- Produces: `WatchPartyListController { RxList<WatchParty> parties; RxBool loading; bool get enabled; Future<void> refreshParties(); }`; tapping a card or a successful join navigates to the watch route with `Get.toNamed(<watch route>, arguments: {...existing episode args..., 'partyId': id})` — read how episode taps navigate today (search `Get.toNamed` in the anime-detail/up-next code) and add `partyId` to that exact shape; Task 9 reads it back.

- [ ] **Step 1: Build the shelf** by copying the structure of `lib/app/modules/HiAnimeHome/views/home_best_shelf.dart` (heights, paddings, shimmer, `memCacheWidth: 300`): poster + gradient scrim, LIVE badge (8px dot + label; wrap the pulse in a check of `MediaQuery.disableAnimationsOf(context)`), title 2-line ellipsis, avatar stack (3 × 20px circles overlapped −6px, "+N" chip), header row with the section title and a `TextButton` "Join with code". Shelf renders `SizedBox.shrink()` when `!enabled` or (list empty && !loading && no error) — except the empty-but-enabled state shows the single "Start a party" card.
- [ ] **Step 2: Create sheet** — `showModalBottomSheet`: name field (prefilled `'Watching <animeTitle>'`, maxLength 80), Public/Private `SegmentedButton` with one-line captions, episode summary row (poster thumb + title; when opened from home, an episode picker built from the user's watch history — read `LocalStorageService` for the recent-episodes source at execution), Create button with spinner+disable while awaiting; on private success show the code with copy (`Clipboard.setData`) + `Share` (the app's existing share util — search `share` usages). Errors → `AppNotice`.
- [ ] **Step 3: Join-by-code sheet** — single uppercase-autoformatted field (6 chars), validate with `normalizeInviteCode`, inline error text for invalid format, service errors worded: `banned → 'The host removed you from this party'`, `full → 'This party is full'`, `ended → 'This party has ended'`.
- [ ] **Step 4: Manual check** — with the flag off in cached config: nothing renders. Flip local cached `serverConfig` map in a debug session to verify shelf renders against the deployed backend. `flutter analyze` clean; full test suite passes.
- [ ] **Step 5: Commit** — `git commit -m "feat(watch-party): home shelf, create sheet, join by code"`

---

### Task 9: Party room UI in the watch page

**Files:**
- Create: `lib/app/modules/watch-party/views/party_chat_panel.dart` (portrait), `lib/app/modules/watch-party/views/party_chat_overlay.dart` (landscape/fullscreen), `lib/app/modules/watch-party/views/party_member_sheet.dart` (long-press actions)
- Modify: `lib/app/modules/watch-anime/views/watch_anime_view.dart` (mount panel/overlay when `partyId` argument present), `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart` (join on open, confirm-on-back, expose playhead to the party controller)

**Interfaces:**
- Consumes: `WatchPartyController` (Task 7) found via `Get.find` after the binding registers it when `partyId` is in the route arguments.
- Produces: the shipped room UX per spec §3.4. Non-negotiables from the spec, restated for the implementer: reversed `ListView.builder` with `ValueKey(message.id)`; stick-to-bottom only when already at bottom, else a "new messages" chip that scrolls down on tap; presence strip (avatars + `mm:ss` playhead chips, crown on host); long-press message/member → `party_member_sheet` with Report / Block for me / (host) Kick / Ban — destructive rows in `colorScheme.error` with a confirm step; send button with cooldown ring (`TweenAnimationBuilder` over the remaining ms from Task 3's `sendCooldownRemainingMs`); pending messages at 60% opacity; "reconnecting…" pill bound to `controller.reconnecting`; overlay text on a `Colors.black54`-minimum scrim; back press → "Leave the party?" confirm (reuse the app's existing dialog style; `Navigator.pop`, never `Get.back` after a snackbar — see memory `getx-snackbar-back-trap`).
- Blocked users: filter chat rows through the existing block list (find it in `LocalStorageService`/comment code at execution) in the panel's message selector, not in the controller (the state keeps all rows; the view filters).

- [ ] **Step 1: Portrait panel + wiring; Step 2: landscape overlay; Step 3: long-press sheet + confirms.** Each step: build, `flutter analyze` clean, run on device.
- [ ] **Step 4: Device pass on the phone (portrait + landscape)** — two accounts: join, chat both ways, nudge latency subjectively < 3s, kick/ban from the host account and observe the removed client's dialog, leave-confirm, wakelock stays on (screen must not sleep — the watch page already holds it).
- [ ] **Step 5: Commit** — `git commit -m "feat(watch-party): room chat UI, presence, host controls"`

---

### Task 10: Tablet pass, flag rollout, release notes

- [ ] **Step 1: Tablet device pass** (Xiaomi tablet — NavigationRail shell; see memory `device-testing-workflow`): shelf layout, sheet widths, overlay in landscape.
- [ ] **Step 2: Full suite + `flutter analyze`** — all green, no new issues.
- [ ] **Step 3: Rollout** per spec §6: backend already live (Tasks 4–5); ship the app release with the flag absent; after the release is stable, `PATCH` `watchPartyEnabled: true` into `noonAnime/appConfig` (same Firestore REST call used for `minSupportedVersionCode` — see memory `anr-state-2026-08`).
- [ ] **Step 4: Update memory** (`watch-party-plan.md`): mark shipped state, record anything unverified.

---

## Self-Review (done at write time)

- **Spec coverage:** §2.1→T4s2, §2.2→T4/T5, §2.3→T4 (`lazy_expire`), §2.4→T5 (`nudge`)+T6 (routing), §3.1→T1+T8 gating, §3.2→T6–T9 files, §3.3→T7, §3.4→T8/T9, §3.5→T5 `report`+T9 sheet+block filter, §4→T4 caps/T5 sort, §5→tests in T1–T3/T6/T7 + T4/T5 curl + T9/T10 device, §6→T10. No gaps found.
- **Type consistency:** `PartyPollResponse` field names match between T1 tests, T2 merge, and T5's PHP response; `partyIdFromNudge` signature consistent T6/T7; `WatchParty.fromJson` reads `visibility`/`status` strings which T4's `party_json` emits.
- **Known seam (explicit, not a placeholder):** backend auth/DB/FCM helper names are discovered in T4s1/T5s1 and substituted — the only degrees of freedom; response shapes are locked by the Dart tests.
