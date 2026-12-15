# Watch Party Sync, VIP Episode Control, Join-Ad Pass, Party Page — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Members of a watch party follow the VIP host's episode, time and pause state; non-VIP viewers watch one rewarded ad to join (a session pass); members get a dedicated party page (player + chat) with a credits-style chat overlay over the video.

**Architecture:** Host state (episode, playhead, paused) rides on the host's existing `poll` and comes back to every member in the poll response; a pure `PartyFollowPolicy` turns that into seek/pause/switch actions the watch controller executes through a small `PartyFollowTarget` interface. The join gate wraps the two join paths with the rewarded-ad flow and records a per-party pass that suppresses the per-episode unlock gate while following. The player stack is extracted from the 1,900-line watch view into `watch_player.dart` so a new `PartyRoomView` (route `/party-room`, same controller/binding as the watch page) can compose player + room only; `PartyCreditsOverlay` floats messages up the right edge of the player.

**Tech Stack:** Flutter 3.x / Dart 3, GetX 4.7.2, flutter_inappwebview (player bridge via `evaluateJavascript` + JS handlers), get_storage, google_mobile_ads via `AdsService`, PHP 8.3 + MySQL on the aaPanel VPS (`party.php`), FCM topic nudges.

**Spec:** `docs/superpowers/specs/2026-09-01-watch-party-sync-design.md`

## Global Constraints

- Existing theme only: Mulish, current dark palette (`AppColors.hiAnime` accent, `Color(0xFF121212)` dark, `Color(0xFF1E1E1E)` surface). No new fonts or colours.
- No new Firestore reads or flags; `watchPartyEnabled` governs everything (memory: `firestore-cache-first-rule`).
- Backend changes are additive; old clients must keep working against the deployed `party.php`. Deploy backend before the app.
- Follow cadence: host **5 s**, followers **5 s**, everyone else unchanged (15 s / nudge). Drift dead-band **6 s**. Credits overlay: rise **9 s**, max **6** lines, width 42 % of player (min 140 dp, max 320 dp), 12 dp insets.
- Reward result `null` (ads unavailable) counts as granted for the join pass.
- `flutter analyze` must report no new warnings/errors (baseline: 130 infos); `flutter test` fully green before every commit.
- Commit messages: `type(scope): summary`, trailer lines `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>` and `Claude-Session: https://claude.ai/code/session_01L3Xbh46bfeqUVr7euoTTgA`.
- Backend deploy: paramiko to `root@185.194.218.69`, upload via `cat > file` (SFTP broken), `php -l` before `mv`, `md5sum` must equal the local copy `docs/superpowers/plans/assets/party.php`; nginx swallows 404 bodies (never parse a 404). See memory `backend-topology`, `watch-party-plan`.
- Version for release: `14.10.05+141005` (141003 is burned).

---

## File Structure

| File | Responsibility |
|---|---|
| `docs/superpowers/plans/assets/party.php` (deployed copy) | `poll`: host state write + `host` block; VIP-gated episode switch |
| `docs/superpowers/plans/assets/watch_party_schema.sql` | `ALTER TABLE watchParties` for host state |
| `lib/app/model/watch_party.dart` | `HostState` + `PartyPollResponse.host` |
| `lib/app/data/watch_party_service.dart` | `poll(...)` host params |
| `lib/app/utils/party_follow_policy.dart` | pure follow decisions |
| `lib/app/utils/party_passes.dart` | in-memory join passes |
| `lib/app/modules/watch-party/controllers/watch_party_controller.dart` | host state Rx, follow mode, cadence, policy dispatch |
| `lib/app/modules/watch-party/views/party_join_gate.dart` | rewarded opt-in before joining |
| `lib/app/modules/watch-party/views/watch_party_navigation.dart` | gate wiring, member → party page routing |
| `lib/app/modules/watch-party/views/join_by_code_sheet.dart` | gate wiring |
| `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart` | `PartyFollowTarget` impl, host switch notify, VIP lock, follower confirm, pass-aware unlock gate |
| `lib/app/modules/watch-anime/views/watch_player.dart` | extracted player stack (`WatchPlayer`) |
| `lib/app/modules/watch-anime/views/watch_anime_view.dart` | imports `WatchPlayer`; player-bridge `paused` reporting |
| `lib/app/modules/watch-party/views/party_room_view.dart` | member page: player + room |
| `lib/app/modules/watch-party/views/party_mode_chip_row.dart` | Following / Free watch / episode-only chip + credits toggle |
| `lib/app/modules/watch-party/views/party_credits_overlay.dart` | credits-style scrolling messages over the player |
| `lib/app/routes/app_routes.dart`, `app_pages.dart` | `PARTY_ROOM` |
| tests under `test/` | one file per pure unit + widget tests named below |

---

### Task 1: Backend — host state on `poll`, VIP-gated episode switch

**Files:**
- Modify: `docs/superpowers/plans/assets/watch_party_schema.sql` (append)
- Modify: `docs/superpowers/plans/assets/party.php` — `case 'poll'` (search `case 'poll': {`)

**Interfaces:**
- Consumes: existing `partyIsVip($uid)`, `insertSystemMessage(...)`, `invalidateListCache()`, `nudge($partyId, $kind)`, `fail($code,$msg)`, `out($arr)`.
- Produces: poll request params `paused` (0/1), `episodePath`, `animeTitle`, `detailUrl`, `posterUrl` (host only); poll response key `host` = `{episodePath, animeTitle, detailUrl, posterUrl, playheadSeconds|null, paused(bool), ageSeconds|null}`; HTTP 403 body `{"error":"Go VIP to change episodes while hosting."}` for a non-VIP host episode change.

- [ ] **Step 1: Append the migration to the schema file**

```sql
-- 2026-09-01 host sync (additive)
ALTER TABLE `watchParties`
  ADD COLUMN `hostPlayheadSeconds` INT NULL,
  ADD COLUMN `hostPaused` TINYINT NOT NULL DEFAULT 0,
  ADD COLUMN `hostStateAt` DATETIME NULL;
```

- [ ] **Step 2: Apply the migration on the VPS** (idempotent: check `information_schema` first)

```python
import paramiko
php = r'''require "configuration.php";
$has=$connection->query("SELECT COUNT(*) c FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='watchParties' AND COLUMN_NAME='hostStateAt'")->fetch_assoc()['c'];
if(!$has){ $connection->query("ALTER TABLE watchParties ADD COLUMN hostPlayheadSeconds INT NULL, ADD COLUMN hostPaused TINYINT NOT NULL DEFAULT 0, ADD COLUMN hostStateAt DATETIME NULL"); echo "altered\n"; } else echo "already\n";'''
c=paramiko.SSHClient(); c.set_missing_host_key_policy(paramiko.AutoAddPolicy()); c.connect('185.194.218.69',username='root',password='7815workearn',timeout=20)
i,o,e=c.exec_command('cd /www/wwwroot/hindianime.mugenstream.fun && cat > /tmp/m.php && php /tmp/m.php; rm -f /tmp/m.php'); i.write('<?php\n'+php); i.channel.shutdown_write(); print(o.read().decode(), e.read().decode()); c.close()
```
Expected: `altered` (or `already` on re-run).

- [ ] **Step 3: Extend `case 'poll'`** — after the party row is loaded, change the SELECT to include the host columns, and after the member heartbeat update add the host-state write and episode switch. Replace the party SELECT:

```php
$stmt = $connection->prepare('SELECT id, hostUid, status, episodePath, animeTitle, detailUrl, posterUrl,
    hostPlayheadSeconds, hostPaused, hostStateAt,
    TIMESTAMPDIFF(SECOND, hostStateAt, NOW()) AS hostAgeSeconds
    FROM watchParties WHERE id=?');
```

Insert directly after the existing `$u->close();` (member heartbeat):

```php
// ---- Host state (host only). Every host poll stores time + paused; an
// episode change is VIP-only and announces itself to the room.
if ($uid === $party['hostUid']) {
    $hostPlayhead = $hasPlayhead ? (int)$input['playheadSeconds'] : null;
    $hostPaused = (isset($input['paused']) && ($input['paused'] === '1' || $input['paused'] === 1 || $input['paused'] === true)) ? 1 : 0;
    $newPath = isset($input['episodePath']) ? trim((string)$input['episodePath']) : '';
    $switching = $newPath !== '' && $newPath !== $party['episodePath'];
    if ($switching) {
        if (!partyIsVip($uid)) fail(403, 'Go VIP to change episodes while hosting.');
        if (partyStrLen($newPath) > 500) fail(400, 'episodePath too long');
        $animeTitle = isset($input['animeTitle']) && $input['animeTitle'] !== '' ? substr((string)$input['animeTitle'], 0, 255) : $party['animeTitle'];
        $detailUrl  = isset($input['detailUrl'])  && $input['detailUrl']  !== '' ? substr((string)$input['detailUrl'], 0, 500)  : $party['detailUrl'];
        $posterUrl  = isset($input['posterUrl'])  && $input['posterUrl']  !== '' ? substr((string)$input['posterUrl'], 0, 500)  : $party['posterUrl'];
        $sw = $connection->prepare('UPDATE watchParties SET episodePath=?, animeTitle=?, detailUrl=?, posterUrl=?,
            hostPlayheadSeconds=?, hostPaused=?, hostStateAt=NOW(), lastActiveAt=NOW() WHERE id=?');
        $sw->bind_param('ssssiii', $newPath, $animeTitle, $detailUrl, $posterUrl, $hostPlayhead, $hostPaused, $partyId);
        $sw->execute(); $sw->close();
        $m = $connection->prepare('SELECT displayName, photoUrl, isVip FROM watchPartyMembers WHERE partyId=? AND uid=?');
        $m->bind_param('is', $partyId, $uid); $m->execute(); $host = $m->get_result()->fetch_assoc(); $m->close();
        insertSystemMessage($partyId, $uid, $host['displayName'] ?? 'Host', $host['photoUrl'] ?? null, (int)($host['isVip'] ?? 0),
            ($host['displayName'] ?? 'Host') . ' moved to ' . partyEpisodeLabel($newPath));
        invalidateListCache();
        nudge($partyId, 'episode');
        $party['episodePath'] = $newPath; $party['animeTitle'] = $animeTitle;
        $party['detailUrl'] = $detailUrl; $party['posterUrl'] = $posterUrl;
    } else {
        $hs = $connection->prepare('UPDATE watchParties SET hostPlayheadSeconds=?, hostPaused=?, hostStateAt=NOW() WHERE id=?');
        $hs->bind_param('iii', $hostPlayhead, $hostPaused, $partyId);
        $hs->execute(); $hs->close();
    }
    $party['hostPlayheadSeconds'] = $hostPlayhead; $party['hostPaused'] = $hostPaused; $party['hostAgeSeconds'] = 0;
}
```

Add the label helper next to `partyStrLen`:

```php
/// "Ep 12" / "S2 · Ep 3" from `/episode/<slug>-<season>x<episode>/`, or the
/// bare path when it names no episode (mirrors the app's partyEpisodeLabel).
function partyEpisodeLabel($path) {
    if (preg_match('~^/episode/.+-(\d+)x(\d+)/?$~', $path, $m)) {
        $s = (int)$m[1]; $e = (int)$m[2];
        return $s <= 1 ? "Ep $e" : "S$s · Ep $e";
    }
    return 'a new episode';
}
```

Add the `host` block to the poll `out(...)` (find the final `out([...])` of the poll case and add the key):

```php
'host' => [
    'episodePath' => $party['episodePath'],
    'animeTitle' => $party['animeTitle'],
    'detailUrl' => $party['detailUrl'],
    'posterUrl' => $party['posterUrl'],
    'playheadSeconds' => $party['hostPlayheadSeconds'] !== null ? (int)$party['hostPlayheadSeconds'] : null,
    'paused' => (bool)$party['hostPaused'],
    'ageSeconds' => $party['hostStateAt'] !== null ? (int)$party['hostAgeSeconds'] : null,
],
```

- [ ] **Step 4: Deploy** (same snippet as memory: upload to `.new`, `php -l`, `mv`, `chown www:www`, print `md5sum`; compare to local md5).

- [ ] **Step 5: Curl matrix** (create three test users via `POST /user`, one made VIP by setting `proUntil = CURDATE()+1` through a temporary PHP script; end + delete rows afterwards):

```
1. VIP host creates party P; host poll with playheadSeconds=30&paused=1  -> 200, response.host.playheadSeconds==30, paused==true, ageSeconds==0
2. member poll (other uid)                                              -> 200, host block present, ageSeconds >= 0
3. host poll episodePath=/episode/naruto-shippuden-1x2/                 -> 200; list shows new episodePath; messages contain "moved to Ep 2"
4. non-VIP host (second party) poll with a different episodePath        -> 403 body {"error":"Go VIP to change episodes while hosting."}
5. member poll with episodePath (must be ignored)                       -> 200, party episodePath unchanged
6. old-shape poll (no new params) from host                             -> 200, host block present
```
Expected: every line as stated. Record the outputs in the commit message body.

- [ ] **Step 6: Commit**

```bash
git add docs/superpowers/plans/assets/party.php docs/superpowers/plans/assets/watch_party_schema.sql
git commit -m "feat(watch-party): host state on poll, VIP-gated episode switch (deployed)"
```

---

### Task 2: Client model + service — `HostState`, `PartyPollResponse.host`, poll params

**Files:**
- Modify: `lib/app/model/watch_party.dart` (`PartyPollResponse`, add `HostState`)
- Modify: `lib/app/data/watch_party_service.dart:156-166` (`poll`)
- Test: `test/watch_party_model_test.dart` (append)

**Interfaces:**
- Produces:
  ```dart
  class HostState { final String episodePath, animeTitle, detailUrl, posterUrl; final int? playheadSeconds; final bool paused; final int? ageSeconds; }
  PartyPollResponse.host : HostState?   // null on old backends
  Future<PartyPollResponse> poll(int id, {required int afterId, int? playheadSeconds, bool? paused, String? episodePath, String? animeTitle, String? detailUrl, String? posterUrl})
  ```

- [ ] **Step 1: Failing test**

```dart
test('PartyPollResponse parses the host block and tolerates its absence', () {
  final r = PartyPollResponse.fromJson({
    'status': 'live', 'members': [], 'messages': [],
    'host': {'episodePath': '/episode/naruto-shippuden-1x2/', 'animeTitle': 'Naruto Shippuden',
             'detailUrl': '/series/naruto-shippuden/', 'posterUrl': 'https://x/p.jpg',
             'playheadSeconds': 812, 'paused': true, 'ageSeconds': 3},
  });
  expect(r.host?.episodePath, '/episode/naruto-shippuden-1x2/');
  expect(r.host?.playheadSeconds, 812);
  expect(r.host?.paused, isTrue);
  expect(r.host?.ageSeconds, 3);
  final old = PartyPollResponse.fromJson({'status': 'live'});
  expect(old.host, isNull);
  final nulls = PartyPollResponse.fromJson({'host': {'episodePath': '/e', 'playheadSeconds': null, 'ageSeconds': null}});
  expect(nulls.host?.playheadSeconds, isNull);
  expect(nulls.host?.paused, isFalse);
});
```

- [ ] **Step 2: Run** `flutter test test/watch_party_model_test.dart` → FAIL (`host` undefined).

- [ ] **Step 3: Implement** in `watch_party.dart`:

```dart
/// What the host is watching right now, as reported on their last poll.
class HostState {
  final String episodePath;
  final String animeTitle;
  final String detailUrl;
  final String posterUrl;
  final int? playheadSeconds;
  final bool paused;
  /// Seconds since the host reported this; null when they never have.
  final int? ageSeconds;
  const HostState({required this.episodePath, this.animeTitle = '', this.detailUrl = '', this.posterUrl = '',
      this.playheadSeconds, this.paused = false, this.ageSeconds});
  factory HostState.fromJson(Map<String, dynamic> json) => HostState(
        episodePath: '${json['episodePath'] ?? ''}',
        animeTitle: '${json['animeTitle'] ?? ''}',
        detailUrl: '${json['detailUrl'] ?? ''}',
        posterUrl: '${json['posterUrl'] ?? ''}',
        playheadSeconds: json['playheadSeconds'] == null ? null : int.tryParse('${json['playheadSeconds']}'),
        paused: json['paused'] == true || json['paused'] == 1 || json['paused'] == '1',
        ageSeconds: json['ageSeconds'] == null ? null : int.tryParse('${json['ageSeconds']}'),
      );
}
```
Add `final HostState? host;` to `PartyPollResponse` (constructor param `this.host`), and in `fromJson`: `host: json['host'] is Map ? HostState.fromJson(Map<String, dynamic>.from(json['host'])) : null,`.

In the service:

```dart
Future<PartyPollResponse> poll(int id, {required int afterId, int? playheadSeconds, bool? paused,
    String? episodePath, String? animeTitle, String? detailUrl, String? posterUrl}) async {
  final uid = _requireUid();
  final data = await _get('poll', {
    'uid': uid, 'partyId': id, 'afterId': afterId,
    if (playheadSeconds != null) 'playheadSeconds': playheadSeconds,
    if (paused != null) 'paused': paused ? '1' : '0',
    if (episodePath != null && episodePath.isNotEmpty) 'episodePath': episodePath,
    if (animeTitle != null && animeTitle.isNotEmpty) 'animeTitle': animeTitle,
    if (detailUrl != null && detailUrl.isNotEmpty) 'detailUrl': detailUrl,
    if (posterUrl != null && posterUrl.isNotEmpty) 'posterUrl': posterUrl,
  });
  if (data is! Map) throw WatchPartyException('Unexpected response.');
  return PartyPollResponse.fromJson(Map<String, dynamic>.from(data));
}
```

- [ ] **Step 4: Run** the model test → PASS; `flutter analyze lib/app/model lib/app/data/watch_party_service.dart` → no issues.

- [ ] **Step 5: Commit** `feat(watch-party): HostState in poll responses; host params on poll`.

---

### Task 3: `PartyFollowPolicy` (pure) + tests

**Files:**
- Create: `lib/app/utils/party_follow_policy.dart`
- Test: `test/party_follow_policy_test.dart`

**Interfaces:**
- Consumes: `HostState` (Task 2).
- Produces:
  ```dart
  enum FollowKind { none, switchEpisode, seek, pause, play, episodeOnly }
  class FollowAction { final FollowKind kind; final String? episodePath; final int? seconds; }
  const int kFollowDeadBandSeconds = 6;
  const Duration kUserPauseGrace = Duration(seconds: 10);
  FollowAction decideFollow({required HostState host, required String myEpisodePath, required int? myPlayhead,
      required bool myPaused, required bool canSeek, required bool following, DateTime? userPausedAt, required DateTime now})
  Duration partyPollDelay({required bool fcmHealthy, required bool syncing})   // 5s when syncing (host or follower), else nextPollDelay
  ```

- [ ] **Step 1: Failing tests**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/model/watch_party.dart';
import 'package:suge_anime/app/utils/party_follow_policy.dart';

void main() {
  final now = DateTime(2026, 9, 1, 12);
  HostState host({String path = '/episode/a-1x1/', int? at = 100, bool paused = false, int? age = 2}) =>
      HostState(episodePath: path, playheadSeconds: at, paused: paused, ageSeconds: age);
  FollowAction go({HostState? h, String mine = '/episode/a-1x1/', int? my = 100, bool myPaused = false,
          bool canSeek = true, bool following = true, DateTime? pausedAt}) =>
      decideFollow(host: h ?? host(), myEpisodePath: mine, myPlayhead: my, myPaused: myPaused,
          canSeek: canSeek, following: following, userPausedAt: pausedAt, now: now);

  test('not following -> none', () => expect(go(following: false).kind, FollowKind.none));
  test('different episode -> switchEpisode', () {
    final a = go(h: host(path: '/episode/a-1x2/'));
    expect(a.kind, FollowKind.switchEpisode); expect(a.episodePath, '/episode/a-1x2/');
  });
  test('cannot seek -> episodeOnly, even with drift', () =>
      expect(go(canSeek: false, my: 0).kind, FollowKind.episodeOnly));
  test('host paused, I am playing -> pause', () =>
      expect(go(h: host(paused: true), myPaused: false).kind, FollowKind.pause));
  test('host playing, I paused myself 3s ago -> none (grace)', () =>
      expect(go(myPaused: true, pausedAt: now.subtract(const Duration(seconds: 3))).kind, FollowKind.none));
  test('host playing, I paused 30s ago -> play', () =>
      expect(go(myPaused: true, pausedAt: now.subtract(const Duration(seconds: 30))).kind, FollowKind.play));
  test('drift within dead-band -> none; beyond -> seek to host+age', () {
    expect(go(my: 105).kind, FollowKind.none);           // target 102, drift 3
    final s = go(my: 90);                                // target 102, drift 12
    expect(s.kind, FollowKind.seek); expect(s.seconds, 102);
  });
  test('host paused: target ignores age', () {
    final s = go(h: host(paused: true, at: 50, age: 40), myPaused: true, my: 80, pausedAt: now.subtract(const Duration(minutes: 1)));
    expect(s.kind, FollowKind.seek); expect(s.seconds, 50);
  });
  test('no host playhead -> none', () => expect(go(h: host(at: null)).kind, FollowKind.none));
  test('unknown my playhead -> none', () => expect(go(my: null).kind, FollowKind.none));
  test('partyPollDelay: 5s when syncing, else the room default', () {
    expect(partyPollDelay(fcmHealthy: true, syncing: true), const Duration(seconds: 5));
    expect(partyPollDelay(fcmHealthy: true, syncing: false), const Duration(seconds: 15));
    expect(partyPollDelay(fcmHealthy: false, syncing: false), const Duration(seconds: 5));
  });
}
```

- [ ] **Step 2: Run** → FAIL (file missing).

- [ ] **Step 3: Implement**

```dart
import 'package:suge_anime/app/model/watch_party.dart';
import 'package:suge_anime/app/modules/watch-party/controllers/watch_party_controller.dart' show nextPollDelay;

enum FollowKind { none, switchEpisode, seek, pause, play, episodeOnly }

class FollowAction {
  final FollowKind kind;
  final String? episodePath;
  final int? seconds;
  const FollowAction._(this.kind, {this.episodePath, this.seconds});
  static const none = FollowAction._(FollowKind.none);
  static const pause = FollowAction._(FollowKind.pause);
  static const play = FollowAction._(FollowKind.play);
  static const episodeOnly = FollowAction._(FollowKind.episodeOnly);
  const FollowAction.switchEpisode(String path) : this._(FollowKind.switchEpisode, episodePath: path);
  const FollowAction.seek(int s) : this._(FollowKind.seek, seconds: s);
}

/// Members never seek for drift under this: two polls of jitter would
/// otherwise turn into a seek war between the host's report and the
/// member's player.
const int kFollowDeadBandSeconds = 6;

/// A member who paused on purpose keeps that pause this long before the
/// host's "playing" wins again.
const Duration kUserPauseGrace = Duration(seconds: 10);

/// One decision per poll. Order matters: mode, episode, seekability,
/// pause state, then time. Pure — see party_follow_policy_test.dart.
FollowAction decideFollow({
  required HostState host,
  required String myEpisodePath,
  required int? myPlayhead,
  required bool myPaused,
  required bool canSeek,
  required bool following,
  DateTime? userPausedAt,
  required DateTime now,
}) {
  if (!following) return FollowAction.none;
  if (host.episodePath.isNotEmpty && host.episodePath != myEpisodePath) {
    return FollowAction.switchEpisode(host.episodePath);
  }
  if (!canSeek) return FollowAction.episodeOnly;
  final hostAt = host.playheadSeconds;
  if (hostAt == null || myPlayhead == null) return FollowAction.none;
  if (host.paused && !myPaused) return FollowAction.pause;
  if (!host.paused && myPaused) {
    final recent = userPausedAt != null && now.difference(userPausedAt) < kUserPauseGrace;
    return recent ? FollowAction.none : FollowAction.play;
  }
  final target = hostAt + (host.paused ? 0 : (host.ageSeconds ?? 0));
  if ((myPlayhead - target).abs() > kFollowDeadBandSeconds) return FollowAction.seek(target);
  return FollowAction.none;
}

/// Hosts and followers exchange time every 5 s; everyone else keeps the
/// room's cadence.
Duration partyPollDelay({required bool fcmHealthy, required bool syncing}) =>
    syncing ? const Duration(seconds: 5) : nextPollDelay(fcmHealthy: fcmHealthy);
```

- [ ] **Step 4: Run** → PASS (11 tests). `flutter analyze lib/app/utils/party_follow_policy.dart` clean.

- [ ] **Step 5: Commit** `feat(watch-party): pure follow policy with dead-band, pause grace, 5s sync cadence`.

---

### Task 4: `PartyPasses` + `PartyJoinGate`

**Files:**
- Create: `lib/app/utils/party_passes.dart`
- Create: `lib/app/modules/watch-party/views/party_join_gate.dart`
- Test: `test/party_passes_test.dart`, `test/party_join_gate_test.dart`

**Interfaces:**
- Consumes: `AdsService` (`adsEnabled`, `showUnlockChoice(title:, message:, posterUrl:, animeTitle:, episodeLabel:)` → `UnlockChoice {dismissed, goVip, watchAd, retry}`, `showRewardedAd(optIn: false)` → `bool?`, `showAdUnavailable(...)`), `Routes.VIP_PAGE`.
- Produces:
  ```dart
  class PartyPasses { static bool has(int partyId); static void grant(int partyId); static void revoke(int partyId); static void clear(); }
  abstract class PartyJoinAds { bool get adsEnabled; Future<UnlockChoice> choose(WatchParty p); Future<bool?> rewarded(); Future<UnlockChoice> unavailable(WatchParty p); Future<void> goVip(); }
  Future<bool> passPartyJoinGate(WatchParty party, {PartyJoinAds? ads})   // true = may join (pass granted or not needed)
  ```

- [ ] **Step 1: Failing tests**

```dart
// test/party_passes_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/utils/party_passes.dart';
void main() {
  setUp(PartyPasses.clear);
  test('grant/has/revoke', () {
    expect(PartyPasses.has(7), isFalse);
    PartyPasses.grant(7);
    expect(PartyPasses.has(7), isTrue);
    expect(PartyPasses.has(8), isFalse);
    PartyPasses.revoke(7);
    expect(PartyPasses.has(7), isFalse);
  });
}
```

```dart
// test/party_join_gate_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:suge_anime/app/controllers/ads_service.dart' show UnlockChoice;
import 'package:suge_anime/app/model/watch_party.dart';
import 'package:suge_anime/app/modules/watch-party/views/party_join_gate.dart';
import 'package:suge_anime/app/utils/party_passes.dart';

class _Ads implements PartyJoinAds {
  @override bool adsEnabled;
  final List<UnlockChoice> choices; final bool? reward; int vipOpens = 0; int rewardedRuns = 0;
  _Ads({this.adsEnabled = true, this.choices = const [UnlockChoice.watchAd], this.reward = true});
  @override Future<UnlockChoice> choose(WatchParty p) async => choices[rewardedRuns.clamp(0, choices.length - 1)];
  @override Future<bool?> rewarded() async { rewardedRuns++; return reward; }
  @override Future<UnlockChoice> unavailable(WatchParty p) async => UnlockChoice.dismissed;
  @override Future<void> goVip() async { vipOpens++; }
}
const _p = WatchParty(id: 5, hostUid: 'h', title: 't', animeTitle: 'a', detailUrl: '/d', episodePath: '/e', posterUrl: '');

void main() {
  setUp(PartyPasses.clear);
  test('ads off -> join, no pass needed', () async {
    expect(await passPartyJoinGate(_p, ads: _Ads(adsEnabled: false)), isTrue);
    expect(PartyPasses.has(5), isFalse);
  });
  test('existing pass -> join without a dialog', () async {
    PartyPasses.grant(5);
    final ads = _Ads();
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(ads.rewardedRuns, 0);
  });
  test('watch ad + reward -> pass granted', () async {
    final ads = _Ads();
    expect(await passPartyJoinGate(_p, ads: ads), isTrue);
    expect(PartyPasses.has(5), isTrue);
  });
  test('reward null (unavailable) counts as granted', () async {
    expect(await passPartyJoinGate(_p, ads: _Ads(reward: null)), isTrue);
    expect(PartyPasses.has(5), isTrue);
  });
  test('reward false -> no join, no pass', () async {
    expect(await passPartyJoinGate(_p, ads: _Ads(reward: false)), isFalse);
    expect(PartyPasses.has(5), isFalse);
  });
  test('dismiss -> no join', () async {
    expect(await passPartyJoinGate(_p, ads: _Ads(choices: const [UnlockChoice.dismissed])), isFalse);
  });
  test('go VIP opens the page; joins only if ads are now off', () async {
    final ads = _Ads(choices: const [UnlockChoice.goVip]);
    expect(await passPartyJoinGate(_p, ads: ads), isFalse);
    expect(ads.vipOpens, 1);
  });
}
```

- [ ] **Step 2: Run** both → FAIL.

- [ ] **Step 3: Implement**

```dart
// lib/app/utils/party_passes.dart
/// Which parties this install has paid the join ad for, this app run.
/// Deliberately in memory: leaving or restarting costs another ad.
class PartyPasses {
  PartyPasses._();
  static final Set<int> _ids = {};
  static bool has(int partyId) => _ids.contains(partyId);
  static void grant(int partyId) => _ids.add(partyId);
  static void revoke(int partyId) => _ids.remove(partyId);
  static void clear() => _ids.clear();
}
```

```dart
// lib/app/modules/watch-party/views/party_join_gate.dart
import 'package:get/get.dart';
import 'package:suge_anime/app/controllers/ads_service.dart';
import 'package:suge_anime/app/model/watch_party.dart';
import 'package:suge_anime/app/routes/app_pages.dart';
import 'package:suge_anime/app/utils/party_passes.dart';
import 'package:suge_anime/app/utils/watch_party_rules.dart';

/// The ad plumbing the gate needs, so tests can drive it without AdMob.
abstract class PartyJoinAds {
  bool get adsEnabled;
  Future<UnlockChoice> choose(WatchParty party);
  Future<bool?> rewarded();
  Future<UnlockChoice> unavailable(WatchParty party);
  Future<void> goVip();
}

class _LiveAds implements PartyJoinAds {
  AdsService get _ads => Get.find<AdsService>();
  @override bool get adsEnabled => _ads.adsEnabled;
  @override Future<UnlockChoice> choose(WatchParty p) => _ads.showUnlockChoice(
      title: 'Join this watch party',
      message: 'Watch a short video to join, or go VIP to join every party with no ads.',
      posterUrl: p.posterUrl, animeTitle: p.animeTitle, episodeLabel: partyEpisodeLabel(p));
  @override Future<bool?> rewarded() => _ads.showRewardedAd(optIn: false);
  @override Future<UnlockChoice> unavailable(WatchParty p) => _ads.showAdUnavailable(
      posterUrl: p.posterUrl, animeTitle: p.animeTitle, episodeLabel: partyEpisodeLabel(p));
  @override Future<void> goVip() async { await Get.toNamed(Routes.VIP_PAGE); }
}

/// Runs before any join. Returns true when the viewer may join: ads are off
/// (VIP / global switch), they already hold this party's pass, or they just
/// earned it. A `null` reward (ads unavailable) is granted, matching the
/// episode unlock's leniency. Never throws.
Future<bool> passPartyJoinGate(WatchParty party, {PartyJoinAds? ads}) async {
  final a = ads ?? _LiveAds();
  if (!a.adsEnabled) return true;
  if (PartyPasses.has(party.id)) return true;
  var choice = await a.choose(party);
  while (true) {
    switch (choice) {
      case UnlockChoice.dismissed:
        return false;
      case UnlockChoice.goVip:
        await a.goVip();
        return !a.adsEnabled;
      case UnlockChoice.watchAd:
      case UnlockChoice.retry:
        final reward = await a.rewarded();
        if (reward == true || reward == null) { PartyPasses.grant(party.id); return true; }
        return false;
    }
  }
}
```
(Check `UnlockChoice`'s actual members in `ads_service.dart`; if it has no `retry`, drop that case. If `showAdUnavailable` needs the retry loop, wire `unavailable` in place of the `null` branch — the spec says `null` is granted, so keep the grant.)

- [ ] **Step 4: Run** → PASS; analyze clean.

- [ ] **Step 5: Commit** `feat(watch-party): join-ad session pass and gate`.

---

### Task 5: Wire the gate into both join paths; members go to the party page route constant

**Files:**
- Modify: `lib/app/modules/watch-party/views/watch_party_navigation.dart` (`joinAndOpenParty`, `openWatchParty`)
- Modify: `lib/app/modules/watch-party/views/join_by_code_sheet.dart` (`_submit`)
- Modify: `lib/app/routes/app_routes.dart`, `lib/app/routes/app_pages.dart` (add `PARTY_ROOM = '/party-room'` → `PartyRoomView` from Task 9; until Task 9 lands, point it at `WatchAnimeView` with `WatchAnimeBinding` so the app compiles)

**Interfaces:**
- Consumes: `passPartyJoinGate` (Task 4).
- Produces: `Future<void> openWatchParty(WatchParty party, {bool asHost = false})` — members navigate to `Routes.PARTY_ROOM`, hosts to `Routes.WATCH_ANIME`, same argument list.

- [ ] **Step 1:** In `joinAndOpenParty`, before `joinParty`:

```dart
if (!await passPartyJoinGate(party)) return;
```
In `join_by_code_sheet.dart` `_submit`, the code path calls `joinByCode` which returns the joined party *after* joining; the gate needs the party first, so: call `joinByCode`, and if `!await passPartyJoinGate(joined)` then `await service.leaveParty(joined.id)` and return (server-side join is cheap and leave is immediate; the member never sees the room). Add a comment saying why the order differs.

- [ ] **Step 2:** In `openWatchParty`, add `{bool asHost = false}` and replace `Get.toNamed(Routes.WATCH_ANIME, ...)` with `Get.toNamed(asHost ? Routes.WATCH_ANIME : Routes.PARTY_ROOM, ...)`. The create sheet's non-episode path (if any still calls `openWatchParty` for a just-created party) passes `asHost: true`.

- [ ] **Step 3:** Routes: `static const PARTY_ROOM = _Paths.PARTY_ROOM;` / `static const PARTY_ROOM = '/party-room';`; GetPage `name: _Paths.PARTY_ROOM, page: () => WatchAnimeView(), binding: WatchAnimeBinding()` (temporary; Task 9 swaps the page).

- [ ] **Step 4:** `flutter analyze` clean; `flutter test` green. Manual: on the emulator with a free account, tapping a strip circle shows "Join this watch party"; dismiss → nothing happens; watch ad → joins.

- [ ] **Step 5: Commit** `feat(watch-party): gate joins behind the session-pass ad; PARTY_ROOM route`.

---

### Task 6: Room controller — host state, follow mode, cadence, policy dispatch

**Files:**
- Modify: `lib/app/modules/watch-party/controllers/watch_party_controller.dart`
- Test: `test/watch_party_loop_test.dart` (append cadence tests if `nextPollDelay` tests live there)

**Interfaces:**
- Consumes: `decideFollow`, `partyPollDelay`, `HostState`.
- Produces on `WatchPartyController`:
  ```dart
  final Rxn<HostState> hostState;
  final RxBool following;               // members only; default true
  final RxBool episodeOnly;             // set by policy when !canSeek
  PartyFollowTarget? followTarget;      // set by the watch controller
  bool? Function()? pausedProvider;     // host: current paused
  String? Function()? episodePathProvider;
  HostEpisode? pendingHostEpisode;      // set by notifyHostEpisode, sent on next poll
  void notifyHostEpisode({required String episodePath, String? animeTitle, String? detailUrl, String? posterUrl}); // host switched; triggers pollNow
  void setFollowing(bool on);           // toggles; on -> immediate _poll
  void noteUserPaused();                // follower paused on purpose
  ```
  and the interface (same file or `lib/app/modules/watch-party/controllers/party_follow_target.dart`):
  ```dart
  abstract class PartyFollowTarget {
    String? get currentEpisodePath; int? get playheadSeconds; bool get paused; bool get canSeek;
    Future<void> openEpisodeByPath(String path, {String? animeTitle, String? detailUrl, String? posterUrl});
    Future<void> seekTo(int seconds); Future<void> pause(); Future<void> play();
  }
  ```

- [ ] **Step 1:** Add the fields above. In `_poll`, pass host fields only when `isHost`:

```dart
final pending = isHost ? pendingHostEpisode : null;
final response = await _service.poll(
  partyId,
  afterId: room.value.lastMessageId,
  playheadSeconds: playheadSecondsProvider?.call(),
  paused: isHost ? pausedProvider?.call() : null,
  episodePath: isHost ? (pending?.episodePath ?? episodePathProvider?.call()) : null,
  animeTitle: pending?.animeTitle, detailUrl: pending?.detailUrl, posterUrl: pending?.posterUrl,
);
if (isClosed) return;
if (pending != null && identical(pending, pendingHostEpisode)) pendingHostEpisode = null;
room.value = room.value.mergePoll(response);
if (response.host != null) { hostState.value = response.host; _applyFollow(response.host!); }
```
A 403 on the host's episode switch must surface once: catch `WatchPartyException` whose message contains 'Go VIP' → `AppNotice.show(title: 'Watch party', message: friendlyPartyErrorMessage(e.message))`, clear `pendingHostEpisode`, do **not** count it as a reconnect failure.

- [ ] **Step 2:** Cadence: replace `Timer.periodic(nextPollDelay(fcmHealthy: _fcmHealthy), ...)` with `Timer.periodic(partyPollDelay(fcmHealthy: _fcmHealthy, syncing: isHost || following.value), ...)` and re-arm the timer in `setFollowing` and after `attach` (host).

- [ ] **Step 3:** Dispatch:

```dart
DateTime? _userPausedAt;
void noteUserPaused() => _userPausedAt = DateTime.now();

Future<void> _applyFollow(HostState host) async {
  final t = followTarget;
  if (t == null || isHost) return;
  final action = decideFollow(host: host, myEpisodePath: t.currentEpisodePath ?? '', myPlayhead: t.playheadSeconds,
      myPaused: t.paused, canSeek: t.canSeek, following: following.value, userPausedAt: _userPausedAt, now: DateTime.now());
  episodeOnly.value = action.kind == FollowKind.episodeOnly;
  try {
    switch (action.kind) {
      case FollowKind.switchEpisode:
        await t.openEpisodeByPath(action.episodePath!, animeTitle: host.animeTitle, detailUrl: host.detailUrl, posterUrl: host.posterUrl);
      case FollowKind.seek: await t.seekTo(action.seconds!);
      case FollowKind.pause: await t.pause();
      case FollowKind.play: await t.play();
      case FollowKind.none: case FollowKind.episodeOnly: break;
    }
  } catch (e) {
    Get.log('[watch-party] follow action ${action.kind} failed: $e');
  }
}
```
`setFollowing(true)` → `_poll()` immediately (re-sync); `setFollowing(false)` → nothing else. `notifyHostEpisode` sets `pendingHostEpisode` then calls `_poll()` (bypassing `shouldPollNow` — it's a user action).

- [ ] **Step 4:** Tests: in `test/watch_party_loop_test.dart` add `partyPollDelay` coverage if not in Task 3; add a controller-level test using the existing test harness pattern (fake service via a `fetch`-style injection is not available here — use `Get.put` of a fake `WatchPartyService` subclass **only if** its constructor no longer needs `LocalStorageService`; otherwise cover `_applyFollow` by extracting it to a top-level `Future<void> applyFollowAction(FollowAction, PartyFollowTarget, HostState)` and testing that with a recording fake target: `switchEpisode` calls `openEpisodeByPath` with the host's anime fields; `seek` calls `seekTo(102)`; `pause`/`play` call their methods; `none`/`episodeOnly` call nothing).

- [ ] **Step 5:** `flutter test`, analyze; **Commit** `feat(watch-party): follow engine dispatch, host state, 5s sync cadence`.

---

### Task 7: Watch controller — follow target, host switch notify, VIP lock, follower confirm, pass-aware unlock, `paused` bridge

**Files:**
- Modify: `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart` (`_wireParty` ~519, `getEpisodeInfo` ~1118, `_startEpisode` ~1140, add `implements PartyFollowTarget`)
- Modify: `lib/app/modules/watch-anime/views/watch_anime_view.dart:1013-1025` (bridge injection) and the `onProgressUpdate` handler (~975)
- Test: `test/watch_anime_party_rules_test.dart` for the two pure helpers below

**Interfaces:**
- Consumes: Task 6 API.
- Produces (pure, in `lib/app/utils/watch_party_rules.dart`):
  ```dart
  bool partyPassCoversEpisode({required bool partyMounted, required bool hasPass, required String episodePath, required String partyEpisodePath});
  bool hostMaySwitchEpisode({required bool isHost, required bool isVip});
  ```
  and on `WatchAnimeController`: `final isPaused = false.obs;` (from the bridge), `bool get canSeek` (= current source is not a wrapped iframe; reuse the same test the view uses: expose `_needsIframeWrapper` by moving it into `lib/app/utils/embed_rules.dart` as `bool needsIframeWrapper(String url)` and import it from both).

- [ ] **Step 1: Failing tests** (append to `test/watch_party_rules_test.dart`):

```dart
test('partyPassCoversEpisode only for the party episode while mounted with a pass', () {
  expect(partyPassCoversEpisode(partyMounted: true, hasPass: true, episodePath: '/e/1', partyEpisodePath: '/e/1'), isTrue);
  expect(partyPassCoversEpisode(partyMounted: true, hasPass: true, episodePath: '/e/2', partyEpisodePath: '/e/1'), isFalse);
  expect(partyPassCoversEpisode(partyMounted: true, hasPass: false, episodePath: '/e/1', partyEpisodePath: '/e/1'), isFalse);
  expect(partyPassCoversEpisode(partyMounted: false, hasPass: true, episodePath: '/e/1', partyEpisodePath: '/e/1'), isFalse);
});
test('hostMaySwitchEpisode requires host + VIP', () {
  expect(hostMaySwitchEpisode(isHost: true, isVip: true), isTrue);
  expect(hostMaySwitchEpisode(isHost: true, isVip: false), isFalse);
  expect(hostMaySwitchEpisode(isHost: false, isVip: true), isFalse);
});
```
Run → FAIL; implement the two one-liners; run → PASS.

- [ ] **Step 2: Bridge `paused`.** In the injected JS add, next to the `timeupdate` listener:
```js
v.addEventListener('pause',()=>window.flutter_inappwebview?.callHandler('onPlaybackState',true));
v.addEventListener('play',()=>window.flutter_inappwebview?.callHandler('onPlaybackState',false));
```
Register a handler `onPlaybackState` beside `onProgressUpdate`: `controller.isPaused.value = args.isNotEmpty && args[0] == true;`. Wrapped embeds never fire it (the probe never injects) — `isPaused` stays false there, and `canSeek` is false, so the policy never acts on it.

- [ ] **Step 3: `PartyFollowTarget` on the controller:**

```dart
@override String? get currentEpisodePath => (currentPlayingEpisode.value?.episodeLink ?? '').toSiteRelativePath().let((p) => p.isEmpty ? null : p);
@override int? get playheadSeconds => playheadSeconds.value;   // rename the Rx read; keep the field name
@override bool get paused => isPaused.value;
@override bool get canSeek { final src = currentPlayingEpisodeVideoSource.value; return src != null && !(src.type == 'iframe' && needsIframeWrapper(src.link)); }
@override Future<void> seekTo(int s) async { await webViewController?.evaluateJavascript(source: "(function(){var v=document.querySelector('video'); if(v){v.currentTime=$s;}})();"); }
@override Future<void> pause() async { await webViewController?.evaluateJavascript(source: "document.querySelector('video')?.pause();"); }
@override Future<void> play() async { await webViewController?.evaluateJavascript(source: "document.querySelector('video')?.play();"); }
@override Future<void> openEpisodeByPath(String path, {String? animeTitle, String? detailUrl, String? posterUrl}) async {
  final target = filteredEpisodes.firstWhereOrNull((e) => (e.episodeLink ?? '').toSiteRelativePath() == path);
  if (target != null) { _followSwitching = true; try { await getEpisodeInfo(episode: target); } finally { _followSwitching = false; } return; }
  // Different anime or a season not loaded: re-resolve like openWatchParty does, then replay in place.
  if (detailUrl == null || detailUrl.isEmpty) throw StateError('episode $path not in this title');
  await reloadTitle(detailUrl: detailUrl, episodeTargetId: path);   // existing re-init path used by deep links; if none exists, implement as: fetch detail via ApiServiceProvider.getAnimeDetail(detailUrl), assign seasons/episodes the way onInit does, then getEpisodeInfo on the match.
}
```
(`let` is not Dart — write it as a two-line getter. `firstWhereOrNull` comes from `package:collection` already in the pubspec via GetX; otherwise write a loop.)

- [ ] **Step 4: Wire** in `_wireParty`: `p.followTarget = this; p.pausedProvider = () => isPaused.value; p.episodePathProvider = () => currentEpisodePath;`.

- [ ] **Step 5: Host switch + locks** at the top of `getEpisodeInfo` (before `_startingEpisode`):

```dart
final p = party.value;
if (p != null && !_followSwitching && episode.id != currentPlayingEpisode.value?.id) {
  if (p.isHost) {
    if (!hostMaySwitchEpisode(isHost: true, isVip: !_ads.adsEnabled)) {
      final go = await Get.dialog<bool>(AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Go VIP to change episodes while hosting'),
        content: const Text('While a watch party is running, only VIP hosts can move the room to another episode.'),
        actions: [TextButton(onPressed: () => Get.back(result: false), child: const Text('Not now')),
                  TextButton(onPressed: () => Get.back(result: true), child: const Text('Go VIP'))]));
      if (go == true) await Get.toNamed(Routes.VIP_PAGE);
      return;
    }
    _pendingHostSwitch = true;   // consumed after _startEpisode succeeds
  } else if (p.following.value) {
    final stop = await Get.dialog<bool>(AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text('Stop following the host?'),
        content: const Text("You'll keep the chat, but your episode and time won't follow the host anymore."),
        actions: [TextButton(onPressed: () => Get.back(result: false), child: const Text('Keep following')),
                  TextButton(onPressed: () => Get.back(result: true), child: const Text('Stop following'))]));
    if (stop != true) return;
    p.setFollowing(false);
  }
}
```
After a successful `_startEpisode` (where `currentPlayingEpisode` is assigned), if `_pendingHostSwitch`: `party.value?.notifyHostEpisode(episodePath: currentEpisodePath!, animeTitle: shortAnimeDetail.title, detailUrl: shortAnimeDetail.detailUrl, posterUrl: shortAnimeDetail.imageUrl); _pendingHostSwitch = false;`. "VIP" for the host = `!_ads.adsEnabled` is wrong when ads are globally off; use `Get.find<GlobalSettingsProvider>().isPro` if such a getter exists (grep `proUntil` in `global_settings_provider.dart`); otherwise add `bool get isVip` there reading `globalProUntilKey`.

- [ ] **Step 6: Pass-aware unlock** in `_startEpisode`:

```dart
final partyEpisode = party.value?.hostState.value?.episodePath ?? party.value?.party.episodePath ?? '';
final covered = partyPassCoversEpisode(partyMounted: party.value != null, hasPass: party.value != null && PartyPasses.has(party.value!.partyId),
    episodePath: (episode.episodeLink ?? '').toSiteRelativePath(), partyEpisodePath: partyEpisode);
if (!alreadyWatched) {
  if (_ads.adsEnabled && !covered && !await _unlockLockedEpisode(episode)) { ... }
```
Revoke the pass in `onClose` when the party ended/removed or the user left: in `_onPartyRoomChanged` and the leave path call `PartyPasses.revoke(p.partyId)`.

- [ ] **Step 7: Follower pause note:** in the `onPlaybackState` handler, when `paused == true` and `party.value != null && !party.value!.isHost` → `party.value!.noteUserPaused()` **only if** the pause wasn't issued by the engine: keep a `_enginePauseUntil = now + 2s` set inside `pause()` and skip the note while inside it.

- [ ] **Step 8:** `flutter analyze` (no new issues), `flutter test` green. Device smoke (emulator, VIP host via a temporary `proUntil` on the test account): host switches episode → room line "moved to Ep 2" → member's player switches within one nudge. **Commit** `feat(watch-party): follow target, host switch, VIP lock, pass-aware unlock, paused bridge`.

---

### Task 8: Extract the player stack into `watch_player.dart`

**Files:**
- Create: `lib/app/modules/watch-anime/views/watch_player.dart`
- Modify: `lib/app/modules/watch-anime/views/watch_anime_view.dart`
- Create: `lib/app/utils/embed_rules.dart` (`needsIframeWrapper`, `isMegaUrl`, `sameHost`, `isPlayerFrame` — the four top-level helpers at view lines 29, 43, 888, 926)

**Interfaces:**
- Produces: `class WatchPlayer extends StatelessWidget { const WatchPlayer({required WatchAnimeController controller, double? heightOverride, double? widthOverride}); }` — exactly `_PlayerWidget`'s constructor; public `PlayerChrome`, `PlayerWebView`, `PlayerCrashedPanel`, `UpNextCard` (same bodies). Constants `kWatchAccent`, `kWatchDark`, `kWatchSurface` for the three colours at view lines 25–27 (the view keeps its private aliases pointing at them).

- [ ] **Step 1:** Move lines 734–1281 of the view (`_PlayerWidget` … `_UpNextCard`) into `watch_player.dart`, renaming: `_PlayerWidget→WatchPlayer`, `_PlayerChrome→PlayerChrome`, `_PlayerWebView→PlayerWebView`, `_PlayerCrashedPanel→PlayerCrashedPanel`, `_UpNextCard→UpNextCard`; replace `_accent/_dark/_surface` with the `k` constants; move the four helpers to `embed_rules.dart` and import them. Do it with a script that slices by the `class`/`bool` line anchors (grep the line numbers fresh — they shift), not by hard-coded numbers.

- [ ] **Step 2:** In the view: `import 'watch_player.dart'; import 'package:suge_anime/app/utils/embed_rules.dart';`, replace the removed references (`_PlayerWidget(` → `WatchPlayer(`, `_PlayerChrome(` → `PlayerChrome(`, `_needsIframeWrapper(` → `needsIframeWrapper(`, etc.).

- [ ] **Step 3:** `dart format`, `flutter analyze` (zero new issues), `flutter test` green, `flutter build apk --debug` succeeds. On the emulator: an episode plays, chrome works, server buttons work (nothing behavioural changed).

- [ ] **Step 4: Commit** `refactor(watch): extract the player stack into watch_player.dart`.

---

### Task 9: `PartyRoomView` + mode chip row; members route there

**Files:**
- Create: `lib/app/modules/watch-party/views/party_room_view.dart`
- Create: `lib/app/modules/watch-party/views/party_mode_chip_row.dart`
- Modify: `lib/app/routes/app_pages.dart` (`PARTY_ROOM` → `PartyRoomView`)
- Test: `test/party_room_view_test.dart`

**Interfaces:**
- Consumes: `WatchPlayer` (Task 8), `PartyChatPanel(controller:)`, `PartyChatOverlay(controller:)`, `WatchPartyController.following/episodeOnly/setFollowing`, `WatchAnimeController` (via `WatchAnimeBinding`).
- Produces: `class PartyRoomView extends GetView<WatchAnimeController>`; `class PartyModeChipRow extends StatelessWidget { const PartyModeChipRow({required WatchPartyController party, required bool creditsOn, required ValueChanged<bool> onCredits}); }`.

- [ ] **Step 1: Failing widget test** — pump `PartyModeChipRow` with a `WatchPartyController` whose `following` is true/false/`episodeOnly` and assert the chip text (`Following host`, `Free watch`, `Following host · episode only`) and that tapping toggles `following` (the controller's `setFollowing` may call `_poll`; construct with `partyIdOverride`/`partyOverride` and register a `WatchPartyService`… if the service can't be built in tests, extract the chip's label logic to a pure `String partyModeLabel({required bool following, required bool episodeOnly})` in `watch_party_rules.dart` and test that plus a render of the widget with `onTap` stubbed).

- [ ] **Step 2: Implement `PartyRoomView`** (portrait / two-pane / fullscreen mirror `_PhoneBody`'s geometry — copy its `LayoutBuilder` + `Obx` block, replacing the episode pane and scroll body):

```dart
class PartyRoomView extends GetView<WatchAnimeController> {
  const PartyRoomView({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kWatchDark,
      body: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, constraints) {
          return Obx(() {
            final party = controller.party.value;
            final fullscreen = controller.isAppFullscreen.value;
            final sideways = constraints.maxWidth > constraints.maxHeight;
            final twoPane = sideways && !fullscreen;
            final railWidth = twoPane ? (constraints.maxWidth * 0.38).clamp(300.0, 420.0) : 0.0;
            final paneWidth = constraints.maxWidth - railWidth;
            final playerHeight = fullscreen ? constraints.maxHeight : (twoPane ? constraints.maxHeight : paneWidth * 9 / 16);
            final player = SizedBox(
              width: paneWidth, height: playerHeight,
              child: Stack(children: [
                WatchPlayer(controller: controller, widthOverride: paneWidth, heightOverride: playerHeight),
                if (party != null && fullscreen) Positioned.fill(child: PartyChatOverlay(controller: party)),
                if (party != null) Positioned.fill(child: PartyCreditsOverlay(controller: party)),   // Task 10
              ]),
            );
            if (party == null) return player;
            final room = Column(children: [
              PartyModeChipRow(party: party, creditsOn: controller.creditsOverlayOn.value, onCredits: controller.setCreditsOverlay),
              Expanded(child: PartyChatPanel(controller: party)),
            ]);
            if (fullscreen) return player;
            return Flex(direction: twoPane ? Axis.horizontal : Axis.vertical, children: [
              player,
              if (twoPane) SizedBox(width: railWidth, height: constraints.maxHeight, child: room) else Expanded(child: room),
            ]);
          });
        }),
      ),
    );
  }
}
```
Back handling: wrap in the same `PopScope` the watch view uses for the leave-party confirm (copy that block; it calls the controller's existing leave-confirm method).

- [ ] **Step 3:** `PartyModeChipRow`: a `Row` with one `ActionChip` (label from `partyModeLabel`, accent when following, `Icons.sync_rounded` / `Icons.sync_disabled_rounded`), tap → `party.setFollowing(!party.following.value)` unless `episodeOnly` (then show an `AppNotice` "This server can't sync time. Switch server to sync."), and an `IconButton(Icons.subtitles_rounded)` toggling credits (accent when on). 44 dp targets.

- [ ] **Step 4:** Route swap in `app_pages.dart`: `page: () => const PartyRoomView()`. `openWatchParty(asHost: false)` (Task 5) now lands members here.

- [ ] **Step 5:** Widget test `party_room_view_test.dart`: with the flag-off harness pattern from `home_party_shelf_test.dart` register a `WatchAnimeController` stub? (It needs the whole player stack — skip rendering the page; test `PartyModeChipRow` + `partyModeLabel` only, and verify on device.) Device: join as member → party page shows player + chips + chat, no episode list / comments; rotate → two-pane; fullscreen → overlay composer.

- [ ] **Step 6:** Analyze, tests, **Commit** `feat(watch-party): party page for members (player + room), mode chip row`.

---

### Task 10: `PartyCreditsOverlay`

**Files:**
- Create: `lib/app/modules/watch-party/views/party_credits_overlay.dart`
- Modify: `lib/app/modules/watch-anime/controllers/watch_anime_controller.dart` (`creditsOverlayOn` Rx + `setCreditsOverlay(bool)` persisted under `partyCreditsOverlay`), `watch_anime_view.dart` (mount over the player when `party.value != null`), `party_room_view.dart` (already mounted in Task 9)
- Test: `test/party_credits_overlay_test.dart`

**Interfaces:**
- Consumes: `WatchPartyController.room` (`PartyRoomState.messages` list of `PartyMessage {id, displayName, body, kind, isVip, pending}`).
- Produces: `class PartyCreditsOverlay extends StatefulWidget { const PartyCreditsOverlay({required WatchPartyController controller, Duration rise = const Duration(seconds: 9), int maxLines = 6}); }` and pure `List<PartyMessage> newCreditLines(List<PartyMessage> messages, int lastSeenId)` in `watch_party_rules.dart`.

- [ ] **Step 1: Failing tests**

```dart
testWidgets('spawns one line per new message, caps at 6, ignores taps, disposes', (tester) async { ... });
```
Concretely: build a `WatchPartyController` with `partyIdOverride: 1, partyOverride: p` (register a no-op `NotificationService`/`WatchPartyService` only if `onInit` needs them — if that is impossible in a test, give the overlay a `messages` `ValueListenable<List<PartyMessage>>` constructor parameter instead of the controller and test through that), pump the overlay inside a 400×225 `SizedBox` in a `Stack` over a `GestureDetector` that records taps; push 8 messages; `pump()`; expect `find.byType(CreditLine)` count == 6; tap the centre → the detector fired; `pump(const Duration(seconds: 10))` → 0 lines; `tester.binding.disableAnimations`-style reduced motion (`MediaQuery(data: MediaQueryData(disableAnimations: true))`) → lines render without a `SlideTransition` and disappear after 5 s. Also `newCreditLines` unit test: returns only messages with `id > lastSeenId`, skipping pending ones.

- [ ] **Step 2: Implement**

```dart
class PartyCreditsOverlay extends StatefulWidget { ... }
class _State extends State<PartyCreditsOverlay> {
  final _lines = <_Line>[]; int _lastSeenId = 0; Worker? _worker;
  @override void initState() { super.initState(); _lastSeenId = widget.controller.room.value.lastMessageId; _worker = ever<PartyRoomState>(widget.controller.room, _onRoom); }
  void _onRoom(PartyRoomState s) {
    final fresh = newCreditLines(s.messages, _lastSeenId);
    if (fresh.isEmpty) return;
    _lastSeenId = fresh.last.id;
    setState(() { for (final m in fresh) { _lines.add(_Line(m, UniqueKey())); } while (_lines.length > widget.maxLines) { _lines.removeAt(0); } });
  }
  void _done(Key k) => setState(() => _lines.removeWhere((l) => l.key == k));
  @override void dispose() { _worker?.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final reduced = MediaQuery.of(context).disableAnimations;
    return IgnorePointer(child: LayoutBuilder(builder: (context, c) {
      final width = (c.maxWidth * 0.42).clamp(140.0, 320.0);
      return Stack(children: [ for (final l in _lines) Positioned(right: 12, bottom: 12, width: width, top: 48,
          child: CreditLine(key: l.key, message: l.message, rise: widget.rise, reduced: reduced, onDone: () => _done(l.key))) ]);
    }));
  }
}
```
`CreditLine`: `SingleTickerProviderStateMixin`, `AnimationController(duration: rise)` (or 5 s when `reduced`); child `Align(alignment: Alignment(1, 1 - 2*t))` via `AnimatedBuilder` (translate only), `Opacity` = 1 until t 0.8 then linear to 0 (`reduced`: static bottom-right, opacity 1 then fade over the last 1 s); `RepaintBoundary`; `controller.forward().whenComplete(onDone)`; dispose the controller. Text: `RichText` with name `TextStyle(fontFamily: 'Mulish', fontSize: 12, fontWeight: FontWeight.w600, color: kWatchAccent)` + body `Colors.white.withValues(alpha: 0.92)`, `shadows: [Shadow(color: Colors.black87, blurRadius: 2, offset: Offset(0, 1))]`, `maxLines: 2, overflow: ellipsis`; system kind → white 70 %, italic, no name.

- [ ] **Step 3:** Controller: `final creditsOverlayOn = (GetStorage().read('partyCreditsOverlay') as bool? ?? true).obs; void setCreditsOverlay(bool on) { creditsOverlayOn.value = on; GetStorage().write('partyCreditsOverlay', on); }`. Mount in the watch view's player `Stack` (where `PartyChatOverlay` is mounted, line ~152): `if (party != null && controller.creditsOverlayOn.value) Positioned.fill(child: PartyCreditsOverlay(controller: party))`, and when on in landscape hide `PartyChatOverlay`'s message list (add `showMessages: !creditsOn` to `PartyChatOverlay`).

- [ ] **Step 4:** Tests green, analyze clean, device: messages rise on the right of the video, chrome still tappable, toggle persists across relaunch. **Commit** `feat(watch-party): credits-style chat overlay over the player`.

---

### Task 11: Release 14.10.05 + device pass

**Files:** `pubspec.yaml` (version), memory/ledger notes.

- [ ] **Step 1:** `flutter test` (all green), `flutter analyze` (≤ baseline infos, zero warnings/errors).
- [ ] **Step 2:** Device pass (phone via internal track, emulator as second client):
  1. Free account joins → ad dialog → reward → party page (player + chat only).
  2. VIP host switches episode → member switches within ~2 s; seeks within one poll; pause/play tracked.
  3. Free-watch toggle stops following; toggling back re-syncs.
  4. Abyss-family server → chip "episode only".
  5. Non-VIP host: picker locked, Go VIP dialog.
  6. Credits overlay: lines rise, taps pass through, toggle persists.
  7. Old 14.10.04 client in the same room: still chats, ignores host block.
- [ ] **Step 3:** `sed -i 's/^version: .*/version: 14.10.05+141005/' pubspec.yaml`; commit `chore(release): bump to 14.10.05+141005`; `flutter build appbundle --release`; deploy to **internal** via `mcp__play-store-mcp__deploy_app` (versionCode 141005); verify on the phone; promote to production + alpha with the Publisher API track PUT (see memory `watch-party-plan` for the exact script).
- [ ] **Step 4:** Update memory `watch-party-plan.md` (sync shipped, what was verified) and the SDD ledger.

---

## Self-review (done while writing)

- **Spec coverage:** §2.1 VIP host lock → Task 7; §2.2 modes → Tasks 6, 9; §2.3 join pass → Tasks 4, 5, 7 (unlock suppression + revoke); §3 backend → Task 1; §4 models → Task 2; §5 policy/wiring/fallback → Tasks 3, 6, 7; §6.1 party page → Tasks 8, 9; §6.2 credits → Task 10; §6.3 chrome → Task 9; §7 perks → Tasks 4, 7; §8 tests → per task; §9 rollout → Task 11.
- **Placeholders:** none; two explicitly conditional instructions (UnlockChoice members, VIP getter name) tell the implementer what to check and what to do in each case.
- **Type consistency:** `HostState`, `FollowAction/FollowKind`, `PartyFollowTarget`, `passPartyJoinGate`, `PartyPasses`, `WatchPlayer`, `PartyModeChipRow`, `PartyCreditsOverlay` are named identically across tasks.
