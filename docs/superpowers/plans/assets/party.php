<?php
// party.php — watch party rooms (Task 4: create, list, join, joinByCode,
// leave, end). A standalone endpoint, deliberately NOT routed through
// index.php's switch(true) router — this file is its own tiny router on
// $_GET['action'], reached directly as /party.php?action=... (nginx's
// try_files serves an existing file before falling back to index.php, so
// this needs no rewrite-rule change).
//
// Auth + DB mirror the comment endpoints in index.php exactly (discovered by
// reading postComment()/commentAuthUid()/commentIsVip() there, both locally
// and on the server, md5-verified identical before trusting them):
//   - DB: `include_once "configuration.php"` gives a mysqli `$connection`
//     (NOT PDO — the brief's require_config()/$pdo stand-in was adapted).
//   - Auth: a uid is only a claim until it is checked against
//     `userTableHindi` (commentAuthUid's pattern) — there is no Firebase
//     Admin token verification anywhere in this backend. requireUid() below
//     mirrors that exactly, exiting 401 instead of echoing status:error so a
//     caller can tell "not signed in" apart from a normal action error.
//   - VIP: `(proUntil >= CURDATE())` against userTableHindi, same as
//     commentIsVip().
//   - displayName/photoUrl are NOT columns on userTableHindi — they are
//     denormalized from the request body at write time, exactly like
//     postComment() does. The client must send them.
error_reporting(E_ALL);
ini_set('display_errors', 0); // never leak a stack trace to a caller
date_default_timezone_set('Asia/Katmandu');
include_once __DIR__ . '/configuration.php'; // -> $connection (mysqli)
require_once __DIR__ . '/fcm.php'; // -> fcmAccessToken()/fcmSendToTopic(), shared with index.php/corn.php

header('Content-Type: application/json');

const CAP_FREE = 25;
const CAP_VIP = 100;
// Excludes 0/O/1/I — matches lib/app/utils/watch_party_rules.dart's
// normalizeInviteCode() exactly (locked contract with Task 1's tests).
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

function out($data) { echo json_encode($data); exit; }
function fail($code, $msg) { http_response_code($code); out(['error' => $msg]); }

/// GET query params merged with a JSON POST body, so every action works
/// however it's called (curl testing included) without caring which verb
/// carried which field.
function readInput() {
    $body = [];
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        $raw = json_decode(file_get_contents('php://input'), true);
        if (is_array($raw)) $body = $raw;
    }
    return array_merge($_GET, $body);
}

/// Mirrors commentAuthUid() in index.php: a uid off the wire is only a claim
/// until it is checked against userTableHindi. Exits 401 on failure rather
/// than echoing 200 + status:error, so a client can tell "not signed in"
/// apart from a normal validation error.
function requireUid($input) {
    global $connection;
    $uid = is_string($input['uid'] ?? null) ? trim($input['uid']) : '';
    if ($uid === '') fail(401, 'uid is required');
    $stmt = $connection->prepare('SELECT uid FROM `userTableHindi` WHERE uid = ?');
    $stmt->bind_param('s', $uid);
    $stmt->execute();
    $found = $stmt->get_result()->fetch_assoc();
    $stmt->close();
    if (!$found) fail(401, 'Unknown account. Sign in and try again.');
    return $uid;
}

/// Mirrors commentIsVip(): proUntil is the single source of VIP everywhere
/// else in this backend, so deriving it a second way here would let the two
/// disagree the first time one of them changed.
function partyIsVip($uid) {
    global $connection;
    if (!is_string($uid) || $uid === '') return false;
    $stmt = $connection->prepare('SELECT (proUntil >= CURDATE()) v FROM `userTableHindi` WHERE uid = ?');
    $stmt->bind_param('s', $uid);
    $stmt->execute();
    $row = $stmt->get_result()->fetch_assoc();
    $stmt->close();
    return !empty($row['v']);
}

/// Character-accurate length/slicing via PCRE, not mbstring — mirrors
/// commentStrLen()/commentSubstr() in index.php (see that file's comment for
/// why: this backend once ran without mbstring, and this stays correct
/// either way for Devanagari display names).
/// "Ep 12" / "S2 · Ep 3" from `/episode/<slug>-<season>x<episode>/`, or a
/// neutral phrase when the path names no episode (mirrors the app's
/// partyEpisodeLabel).
function partyEpisodeLabel($path) {
    if (preg_match('~^/episode/.+-(\d+)x(\d+)/?$~', $path, $m)) {
        $s = (int)$m[1]; $e = (int)$m[2];
        return $s <= 1 ? "Ep $e" : "S$s · Ep $e";
    }
    return 'a new episode';
}

function partyStrLen($s) {
    $n = preg_match_all('/./us', $s);
    return $n === false ? strlen($s) : $n;
}
function partySubstr($s, $start, $len) {
    $chars = preg_split('//u', $s, -1, PREG_SPLIT_NO_EMPTY);
    if ($chars === false) return substr($s, $start, $len);
    return implode('', array_slice($chars, $start, $len));
}

/// Strips zero-width/bidi override and control characters, same set
/// normalizeCommentBody() strips (spoof/layout-wrecking characters), then
/// trims.
function partyCleanText($raw) {
    $body = is_string($raw) ? $raw : '';
    $body = preg_replace('/[\x{200B}-\x{200F}\x{202A}-\x{202E}\x{2066}-\x{2069}]/u', '', $body);
    $body = preg_replace('/[\x{0000}-\x{0008}\x{000B}\x{000C}\x{000E}-\x{001F}]/u', '', $body);
    return trim($body);
}

/// displayName rule, mirroring postComment(): never an email address, capped
/// at 40 characters, blank falls back to a neutral name.
function partyDisplayName($raw) {
    $name = partyCleanText($raw);
    if ($name === '' || strpos($name, '@') !== false) $name = 'NooN viewer';
    return partySubstr($name, 0, 40);
}

/// photoUrl rule, mirroring postComment(): only the app's `avatar:N`
/// sentinel or a real https URL is accepted — this string is handed to
/// every other member's device.
function partyPhotoUrl($raw) {
    $v = is_string($raw) ? trim($raw) : '';
    if ($v === '' || strlen($v) > 255) return null;
    if (preg_match('/^avatar:\d{1,2}$/', $v) || preg_match('#^https://[^\s<>"]+$#', $v)) return $v;
    return null;
}

/// Strips a leading scheme+host, mirroring relativiseDetailUrls() in
/// index.php — see memory "detail-url-absolute-trap": an absolute detailUrl
/// silently breaks the detail page the moment the source domain moves again.
function partyRelative($url) {
    $url = trim((string)$url);
    return preg_replace('#^https?://[^/]+#', '', $url);
}

/// Inserts one `kind='system'` row — "X started/joined/left/party ended".
function insertSystemMessage($partyId, $uid, $displayName, $photoUrl, $isVip, $body) {
    global $connection;
    $stmt = $connection->prepare("INSERT INTO watchPartyMessages
        (partyId, uid, displayName, photoUrl, isVip, kind, body, createdAt)
        VALUES (?,?,?,?,?, 'system', ?, NOW())");
    $stmt->bind_param('isssis', $partyId, $uid, $displayName, $photoUrl, $isVip, $body);
    $stmt->execute();
    $stmt->close();
}

/// Flips a live party to ended and logs the system message. Shared by the
/// `end` action and by `leave` when the leaver is the host — the spec is
/// explicit that host-leaving ends the party the same way `end` does. Both
/// call sites already guard with `status === 'live'` before calling this, so
/// the nudge below always corresponds to a real live->ended transition.
function endPartyInternal($partyId, $uid, $displayName, $photoUrl, $isVip) {
    global $connection;
    $stmt = $connection->prepare("UPDATE watchParties SET status='ended', endedAt=NOW() WHERE id=? AND status='live'");
    $stmt->bind_param('i', $partyId);
    $stmt->execute();
    $stmt->close();
    insertSystemMessage($partyId, $uid, $displayName, $photoUrl, $isVip, 'party ended');
    nudge($partyId, 'ended');
}

/// Coalesced FCM data-only push-to-sync nudge — spec §2.4. At most one send
/// per party per second: the UPDATE only touches the row when the existing
/// lastNudgeAt is NULL or more than 1s old (millisecond-precision column, so
/// a burst of nudges within the same second all lose the race after the
/// first). mysqli reports affected_rows=1 only when a row actually matched
/// AND changed — since NOW(3) differs on every call, a matched row always
/// counts as changed, so affected_rows>0 is exactly "this call won the
/// coalescing window and should send."
///
/// Reuses fcm.php's fcmAccessToken()/fcmSendToTopic() (already required by
/// corn.php and index.php's commentPushSend() for the exact same OAuth
/// dance) rather than inventing a second sender. Data-only: $title/$body are
/// null so fcmBuildMessage() omits the `notification` block entirely — a
/// foregrounded app gets a silent wake to re-poll, nothing renders in the
/// tray, and no chat content ever leaves the DB via push. Same
/// swallow-and-log discipline as commentPushSend(): a chat message, kick, or
/// end must never fail because Google was unreachable.
function nudge($partyId, $kind) {
    global $connection;
    $stmt = $connection->prepare("UPDATE watchParties SET lastNudgeAt = NOW(3)
        WHERE id = ? AND (lastNudgeAt IS NULL OR lastNudgeAt < NOW(3) - INTERVAL 1 SECOND)");
    $stmt->bind_param('i', $partyId);
    $stmt->execute();
    $shouldSend = $stmt->affected_rows > 0;
    $stmt->close();
    if (!$shouldSend) return;

    try {
        $accessToken = fcmAccessToken();
        if (empty($accessToken)) {
            error_log('[party nudge] no access token; skipped party_' . $partyId);
            return;
        }
        fcmSendToTopic($accessToken, 'party_' . $partyId, null, null,
            ['partyId' => (string)$partyId, 'kind' => $kind]);
    } catch (Throwable $e) {
        error_log('[party nudge] party_' . $partyId . ' failed: ' . $e->getMessage());
    }
}

/// Host-only authority for `kick`/`ban`: caller must be the host, and cannot
/// target themselves. Split out from the old kickMember() (fix round 1) so
/// `ban` can run this WITHOUT requiring the target to currently be a member —
/// a departed troublemaker (already left, or already kicked) must still be
/// bannable, and the old combined function's `if (!$member) fail(404, ...)`
/// made that impossible: the ban row never got inserted for anyone who
/// wasn't a member at the exact moment of the call.
function assertHostAuthority($party, $callerUid, $targetUid) {
    if ($party['hostUid'] !== $callerUid) fail(403, 'not host');
    if ($targetUid === $callerUid) fail(400, "You can't kick yourself. End the party instead.");
}

/// Removes $targetUid's membership row if one currently exists: system
/// message, list-cache invalidation (membership count changed), and the
/// `membership` nudge. Returns the removed member's row, or null when there
/// was nothing to remove — that's a normal, non-error outcome for `ban`
/// (banning someone who already left/was kicked still needs the ban row
/// written; there's just no membership left to clean up). `kick` treats a
/// null return as 404 at its call site since kicking implies the target must
/// currently be present.
function removeMemberIfPresent($partyId, $targetUid) {
    global $connection;
    $m = $connection->prepare('SELECT displayName, photoUrl, isVip FROM watchPartyMembers WHERE partyId=? AND uid=?');
    $m->bind_param('is', $partyId, $targetUid);
    $m->execute();
    $member = $m->get_result()->fetch_assoc();
    $m->close();
    if (!$member) return null;

    $del = $connection->prepare('DELETE FROM watchPartyMembers WHERE partyId=? AND uid=?');
    $del->bind_param('is', $partyId, $targetUid);
    $del->execute();
    $del->close();

    insertSystemMessage($partyId, $targetUid, $member['displayName'], $member['photoUrl'], (int)$member['isVip'],
        $member['displayName'] . ' was removed');

    invalidateListCache();
    nudge($partyId, 'membership');
    return $member;
}

/// Lazy expiry + opportunistic pruning — spec §2.3, no cron. A `live` party
/// whose newest heartbeat is >10 minutes old is abandoned, not paused.
function lazyExpire() {
    global $connection;
    $connection->query("UPDATE watchParties p SET p.status='ended', p.endedAt=NOW()
        WHERE p.status='live' AND NOT EXISTS (SELECT 1 FROM watchPartyMembers m
            WHERE m.partyId=p.id AND m.lastSeenAt > NOW() - INTERVAL 10 MINUTE)");
    // A party that just flipped to ended here must not keep serving as
    // "live" from the list cache for up to another 30s — invalidate only
    // when this actually changed a row, so the common case (nothing expired)
    // stays a cheap no-op UPDATE with no extra unlink() per list call.
    if ($connection->affected_rows > 0) {
        invalidateListCache();
    }
    $connection->query("DELETE FROM watchPartyMessages WHERE partyId IN
        (SELECT id FROM watchParties WHERE status='ended' AND endedAt < NOW() - INTERVAL 7 DAY)
        LIMIT 500");
}

/// Serializes the "one live party per host" + "3/day" check-then-insert in
/// `create` against concurrent requests from the same uid (e.g. a client
/// retry on a flaky network). Two SELECTs before an INSERT are not atomic on
/// their own — without this, two racing `create` calls can both pass both
/// checks and leave one host hosting two live parties at once.
///
/// A MySQL named lock rather than a schema constraint: it needs no ALTER on
/// `watchParties`, and the critical section already spans two independent
/// checks (live-party existence, today's count) plus the insert, which a
/// single UNIQUE index cannot express on its own. Scoped to a short 2s wait
/// so a stuck lock (e.g. a crashed request) cannot wedge every future
/// `create` from the same uid — MySQL also auto-releases the lock the moment
/// this request's connection closes, including when `fail()` calls `exit()`
/// mid-critical-section, so no explicit release is needed on the error
/// paths. Keyed on an md5 of the uid (not the raw uid) because GET_LOCK()
/// names are capped at 64 characters and `hostUid` is VARCHAR(64) — a
/// `wp_create_` prefix on the raw uid could exceed that.
function acquireCreateLock($uid) {
    global $connection;
    $name = 'wp_create_' . md5($uid);
    $stmt = $connection->prepare('SELECT GET_LOCK(?, 2) ok');
    $stmt->bind_param('s', $name);
    $stmt->execute();
    $ok = (int)($stmt->get_result()->fetch_assoc()['ok'] ?? 0);
    $stmt->close();
    if ($ok !== 1) fail(503, 'Busy, try again.');
    return $name;
}
function releaseCreateLock($name) {
    global $connection;
    $stmt = $connection->prepare('SELECT RELEASE_LOCK(?)');
    $stmt->bind_param('s', $name);
    $stmt->execute();
    $stmt->close();
}

/// Fix round 1: closes a TOCTOU race in `message`'s 2s-per-uid-per-party rate
/// limit. The throttle was a plain SELECT-then-INSERT with nothing spanning
/// them, so two genuinely concurrent requests from the same uid+party could
/// both pass the SELECT before either INSERT landed — on a plain-uid public
/// endpoint (no per-connection serialization otherwise) that's a scripted
/// flood bypass, not just a theoretical race. Same named-lock pattern as
/// acquireCreateLock(): short 2s wait, fails soft (503) rather than hanging,
/// and MySQL auto-releases the lock the moment this request's connection
/// closes (including via fail()'s exit()), so a crashed request can't wedge
/// a uid's future messages. Keyed on uid+partyId (not uid alone) so one
/// user's rate limit in party A never serializes against their own messages
/// in party B.
function acquireMessageLock($uid, $partyId) {
    global $connection;
    $name = 'wp_msg_' . md5($uid . ':' . $partyId);
    $stmt = $connection->prepare('SELECT GET_LOCK(?, 2) ok');
    $stmt->bind_param('s', $name);
    $stmt->execute();
    $ok = (int)($stmt->get_result()->fetch_assoc()['ok'] ?? 0);
    $stmt->close();
    if ($ok !== 1) fail(503, 'Busy, try again.');
    return $name;
}
function releaseMessageLock($name) {
    global $connection;
    $stmt = $connection->prepare('SELECT RELEASE_LOCK(?)');
    $stmt->bind_param('s', $name);
    $stmt->execute();
    $stmt->close();
}

function partyRow($id) {
    global $connection;
    $stmt = $connection->prepare("SELECT p.*, (SELECT COUNT(*) FROM watchPartyMembers m
        WHERE m.partyId=p.id AND m.lastSeenAt > NOW() - INTERVAL 30 SECOND) memberCount,
        (SELECT h.displayName FROM watchPartyMembers h WHERE h.partyId=p.id AND h.uid=p.hostUid LIMIT 1) hostName
        FROM watchParties p WHERE p.id=?");
    $stmt->bind_param('i', $id);
    $stmt->execute();
    $row = $stmt->get_result()->fetch_assoc();
    $stmt->close();
    return $row;
}

/// Builds the JSON shape WatchParty.fromJson (Task 1) reads. $withCode is
/// true only for the host's own view of the party (create/end response, and
/// join/joinByCode when the caller happens to be the host) — `list` never
/// includes it.
function partyJson($r, $withCode) {
    global $connection;
    $av = $connection->prepare("SELECT photoUrl FROM watchPartyMembers WHERE partyId=?
        AND photoUrl IS NOT NULL ORDER BY joinedAt LIMIT 3");
    $av->bind_param('i', $r['id']);
    $av->execute();
    $res = $av->get_result();
    $avatars = [];
    while ($row = $res->fetch_assoc()) $avatars[] = $row['photoUrl'];
    $av->close();
    return [
        'id' => (int)$r['id'],
        'hostUid' => $r['hostUid'],
        'title' => $r['title'],
        'animeTitle' => $r['animeTitle'],
        'detailUrl' => $r['detailUrl'],
        'episodePath' => $r['episodePath'],
        'posterUrl' => $r['posterUrl'],
        'visibility' => $r['visibility'],
        'inviteCode' => $withCode ? $r['inviteCode'] : null,
        'status' => $r['status'],
        'memberCap' => (int)$r['memberCap'],
        'memberCount' => (int)$r['memberCount'],
        'memberAvatars' => $avatars,
        'hostIsVip' => partyIsVip($r['hostUid']),
        'hostName' => (string)($r['hostName'] ?? ''),
    ];
}

/// A simple 30s file cache for `list`, standing in for the /trending
/// endpoint's handleCache() — that helper lives in index.php and could not
/// be reused without editing index.php (forbidden by the task's guardrails),
/// so this is a small standalone equivalent, open_basedir-safe (written
/// inside the web root). Invalidated by invalidateListCache() on every
/// mutating action, so a caller's own create/join/leave/end is reflected on
/// their very next `list` rather than waiting out the TTL.
define('PARTY_LIST_CACHE_FILE', __DIR__ . '/party_list_cache.json');
function cachedList($computeFn) {
    if (file_exists(PARTY_LIST_CACHE_FILE) && (time() - filemtime(PARTY_LIST_CACHE_FILE)) < 30) {
        $cached = @file_get_contents(PARTY_LIST_CACHE_FILE);
        if ($cached !== false && $cached !== '') {
            $decoded = json_decode($cached, true);
            if (is_array($decoded)) return $decoded;
        }
    }
    $data = $computeFn();
    @file_put_contents(PARTY_LIST_CACHE_FILE, json_encode($data));
    return $data;
}
function invalidateListCache() {
    @unlink(PARTY_LIST_CACHE_FILE);
}

$input = readInput();
$uid = requireUid($input);
$action = $_GET['action'] ?? '';

try {
    switch ($action) {
        case 'create': {
            $title = trim((string)($input['title'] ?? ''));
            $titleLen = partyStrLen($title);
            if ($titleLen < 1 || $titleLen > 80) fail(400, 'title must be 1-80 characters');

            $animeTitle = trim((string)($input['animeTitle'] ?? ''));
            if ($animeTitle === '' || partyStrLen($animeTitle) > 255) fail(400, 'animeTitle is required');

            $detailUrl = partyRelative($input['detailUrl'] ?? '');
            if ($detailUrl === '' || partyStrLen($detailUrl) > 500) fail(400, 'detailUrl is required');

            $episodePath = partyRelative($input['episodePath'] ?? '');
            if ($episodePath === '' || partyStrLen($episodePath) > 500) fail(400, 'episodePath is required');

            $posterUrl = trim((string)($input['posterUrl'] ?? ''));
            if ($posterUrl === '' || partyStrLen($posterUrl) > 500) fail(400, 'posterUrl is required');

            $visibility = is_string($input['visibility'] ?? null) ? $input['visibility'] : 'public';
            if (!in_array($visibility, ['public', 'private'], true)) {
                fail(400, 'visibility must be public or private');
            }

            $displayName = partyDisplayName($input['displayName'] ?? '');
            $photoUrl = partyPhotoUrl($input['photoUrl'] ?? null);
            $isVip = partyIsVip($uid);
            $isVipInt = $isVip ? 1 : 0;
            $memberCap = $isVip ? CAP_VIP : CAP_FREE;

            // The "one live party per host" and "3/day" checks below, plus
            // the insert, all run under a per-uid MySQL named lock: two
            // check-then-insert SELECTs are not atomic on their own, so two
            // concurrent create() calls for the same uid (e.g. a client
            // retry on a flaky network) could otherwise both pass both
            // checks and leave one host hosting two live parties. See
            // acquireCreateLock()'s doc comment for why a named lock rather
            // than a schema constraint.
            $lockName = acquireCreateLock($uid);

            $stmt = $connection->prepare("SELECT id FROM watchParties WHERE hostUid=? AND status='live' LIMIT 1");
            $stmt->bind_param('s', $uid);
            $stmt->execute();
            $existing = $stmt->get_result()->fetch_assoc();
            $stmt->close();
            if ($existing) { releaseCreateLock($lockName); fail(409, 'You already have a live party. End it before starting another.'); }

            $stmt = $connection->prepare('SELECT COUNT(*) c FROM watchParties WHERE hostUid=? AND createdAt >= CURDATE()');
            $stmt->bind_param('s', $uid);
            $stmt->execute();
            $createdToday = (int)($stmt->get_result()->fetch_assoc()['c'] ?? 0);
            $stmt->close();
            if ($createdToday >= 3) { releaseCreateLock($lockName); fail(429, "You've reached today's limit of 3 parties."); }

            $inviteCode = null;
            if ($visibility === 'private') {
                $alphaLen = strlen(CODE_ALPHABET);
                for ($i = 0; $i < 20; $i++) {
                    $candidate = '';
                    for ($j = 0; $j < 6; $j++) $candidate .= CODE_ALPHABET[random_int(0, $alphaLen - 1)];
                    $chk = $connection->prepare('SELECT 1 FROM watchParties WHERE inviteCode=?');
                    $chk->bind_param('s', $candidate);
                    $chk->execute();
                    $collides = $chk->get_result()->fetch_assoc();
                    $chk->close();
                    if (!$collides) { $inviteCode = $candidate; break; }
                }
                // inviteCode itself has a UNIQUE index (schema §2.1), so even
                // a race between two DIFFERENT hosts generating the same
                // code at the same instant is already closed at the DB
                // level — the losing INSERT throws mysqli_sql_exception,
                // caught by the top-level try/catch below as a 500. Not
                // pretty, but safe; retrying `create` gets a fresh code.
                if ($inviteCode === null) { releaseCreateLock($lockName); fail(500, 'Could not generate an invite code. Try again.'); }
            }

            $stmt = $connection->prepare("INSERT INTO watchParties
                (hostUid, title, animeTitle, detailUrl, episodePath, posterUrl, visibility, inviteCode, status, memberCap, createdAt, lastActiveAt)
                VALUES (?,?,?,?,?,?,?,?, 'live', ?, NOW(), NOW())");
            $stmt->bind_param('ssssssssi', $uid, $title, $animeTitle, $detailUrl, $episodePath, $posterUrl, $visibility, $inviteCode, $memberCap);
            $stmt->execute();
            $partyId = $stmt->insert_id;
            $stmt->close();

            // The insert that had to be inside the lock is done; release
            // before the (unrelated to the race) membership/system-message
            // writes so the lock is held for the shortest span that matters.
            releaseCreateLock($lockName);

            $m = $connection->prepare('INSERT INTO watchPartyMembers (partyId, uid, displayName, photoUrl, isVip, joinedAt, lastSeenAt)
                VALUES (?,?,?,?,?,NOW(),NOW())');
            $m->bind_param('isssi', $partyId, $uid, $displayName, $photoUrl, $isVipInt);
            $m->execute();
            $m->close();

            insertSystemMessage($partyId, $uid, $displayName, $photoUrl, $isVipInt, $displayName . ' started the party');

            invalidateListCache();
            out(partyJson(partyRow($partyId), true));
        }

        case 'list': {
            lazyExpire();
            $result = cachedList(function () use ($connection) {
                // Private rooms are listed too (the app badges them and asks
                // for the code on tap); partyJson never exposes inviteCode
                // here. Most viewers first — what the strip and the
                // View-all page both show — VIP host as the tie-break.
                $sql = "SELECT p.*,
                        (SELECT COUNT(*) FROM watchPartyMembers m WHERE m.partyId=p.id AND m.lastSeenAt > NOW() - INTERVAL 30 SECOND) memberCount,
                        (SELECT h.displayName FROM watchPartyMembers h WHERE h.partyId=p.id AND h.uid=p.hostUid LIMIT 1) hostName,
                        (SELECT (u.proUntil >= CURDATE()) FROM userTableHindi u WHERE u.uid = p.hostUid) hostIsVipSort
                    FROM watchParties p
                    WHERE p.status='live'
                    ORDER BY memberCount DESC, hostIsVipSort DESC, p.id DESC
                    LIMIT 60";
                $res = $connection->query($sql);
                $parties = [];
                while ($row = $res->fetch_assoc()) $parties[] = partyJson($row, false);
                return ['parties' => $parties];
            });
            // Clients that know how to present a private room (badge + code
            // sheet) ask for them with includePrivate=1; older clients get
            // the public-only list they were built for. Filtered after the
            // cache so both answers come off the same 30s snapshot.
            if (empty($input['includePrivate'])) {
                $result['parties'] = array_values(array_filter($result['parties'],
                    function ($p) { return ($p['visibility'] ?? 'public') === 'public'; }));
            }
            out($result);
        }

        case 'join':
        case 'joinByCode': {
            $displayName = partyDisplayName($input['displayName'] ?? '');
            $photoUrl = partyPhotoUrl($input['photoUrl'] ?? null);
            $isVip = partyIsVip($uid);
            $isVipInt = $isVip ? 1 : 0;

            if ($action === 'join') {
                $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
                if ($partyId <= 0) fail(400, 'partyId is required');
                $stmt = $connection->prepare("SELECT * FROM watchParties WHERE id=? AND visibility='public'");
                $stmt->bind_param('i', $partyId);
                $stmt->execute();
                $party = $stmt->get_result()->fetch_assoc();
                $stmt->close();
            } else {
                $code = strtoupper(trim((string)($input['inviteCode'] ?? $input['code'] ?? '')));
                if (!preg_match('/^[A-HJ-NP-Z2-9]{6}$/', $code)) fail(400, 'invalid invite code');
                $stmt = $connection->prepare('SELECT * FROM watchParties WHERE inviteCode=?');
                $stmt->bind_param('s', $code);
                $stmt->execute();
                $party = $stmt->get_result()->fetch_assoc();
                $stmt->close();
            }

            if (!$party) fail(404, 'Party not found.');
            $partyId = (int)$party['id'];

            if ($party['status'] !== 'live') fail(410, 'This party has ended.');

            $b = $connection->prepare('SELECT 1 FROM watchPartyBans WHERE partyId=? AND uid=?');
            $b->bind_param('is', $partyId, $uid);
            $b->execute();
            $banned = $b->get_result()->fetch_assoc();
            $b->close();
            if ($banned) fail(403, 'You are banned from this party.');

            $already = $connection->prepare('SELECT 1 FROM watchPartyMembers WHERE partyId=? AND uid=?');
            $already->bind_param('is', $partyId, $uid);
            $already->execute();
            $isMember = (bool)$already->get_result()->fetch_assoc();
            $already->close();

            if (!$isMember) {
                // Deliberately the TOTAL membership row count, not the 30s
                // presence window partyJson()/partyRow() use for the
                // displayed memberCount. A member who's briefly inactive
                // (phone locked, app backgrounded) still occupies a seat —
                // capping against the presence count would let the room
                // overflow past memberCap the moment a few members go quiet.
                $c = $connection->prepare('SELECT COUNT(*) c FROM watchPartyMembers WHERE partyId=?');
                $c->bind_param('i', $partyId);
                $c->execute();
                $memberTotal = (int)($c->get_result()->fetch_assoc()['c'] ?? 0);
                $c->close();
                if ($memberTotal >= (int)$party['memberCap']) fail(403, 'This party is full.');
            }

            $ins = $connection->prepare('INSERT INTO watchPartyMembers (partyId, uid, displayName, photoUrl, isVip, joinedAt, lastSeenAt)
                VALUES (?,?,?,?,?,NOW(),NOW())
                ON DUPLICATE KEY UPDATE lastSeenAt=NOW()');
            $ins->bind_param('isssi', $partyId, $uid, $displayName, $photoUrl, $isVipInt);
            $ins->execute();
            $isNewMember = $connection->affected_rows === 1;
            $ins->close();

            if ($isNewMember) {
                insertSystemMessage($partyId, $uid, $displayName, $photoUrl, $isVipInt, $displayName . ' joined');
                nudge($partyId, 'membership');
            }

            invalidateListCache();
            $withCode = ($uid === $party['hostUid']);
            out(partyJson(partyRow($partyId), $withCode));
        }

        case 'leave': {
            $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
            if ($partyId <= 0) fail(400, 'partyId is required');

            $stmt = $connection->prepare('SELECT * FROM watchParties WHERE id=?');
            $stmt->bind_param('i', $partyId);
            $stmt->execute();
            $party = $stmt->get_result()->fetch_assoc();
            $stmt->close();
            if (!$party) fail(404, 'Party not found.');

            $m = $connection->prepare('SELECT displayName, photoUrl, isVip FROM watchPartyMembers WHERE partyId=? AND uid=?');
            $m->bind_param('is', $partyId, $uid);
            $m->execute();
            $member = $m->get_result()->fetch_assoc();
            $m->close();

            $del = $connection->prepare('DELETE FROM watchPartyMembers WHERE partyId=? AND uid=?');
            $del->bind_param('is', $partyId, $uid);
            $del->execute();
            $removed = $del->affected_rows > 0;
            $del->close();

            if ($removed && $member) {
                insertSystemMessage($partyId, $uid, $member['displayName'], $member['photoUrl'], (int)$member['isVip'], $member['displayName'] . ' left');
            }

            if ($uid === $party['hostUid'] && $party['status'] === 'live') {
                // endPartyInternal already sends its own 'ended' nudge below —
                // an extra 'membership' nudge here would just lose the 1s
                // coalescing race against it and could suppress the more
                // important 'ended' push, so a host's leave-that-ends-the-party
                // does not also nudge 'membership'.
                endPartyInternal(
                    $partyId, $uid,
                    $member['displayName'] ?? 'Host',
                    $member['photoUrl'] ?? null,
                    (int)($member['isVip'] ?? 0)
                );
            } elseif ($removed) {
                nudge($partyId, 'membership');
            }

            invalidateListCache();
            out(['ok' => true]);
        }

        case 'end': {
            $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
            if ($partyId <= 0) fail(400, 'partyId is required');

            $stmt = $connection->prepare('SELECT * FROM watchParties WHERE id=?');
            $stmt->bind_param('i', $partyId);
            $stmt->execute();
            $party = $stmt->get_result()->fetch_assoc();
            $stmt->close();
            if (!$party) fail(404, 'Party not found.');
            if ($party['hostUid'] !== $uid) fail(403, 'not host');

            if ($party['status'] === 'live') {
                $m = $connection->prepare('SELECT displayName, photoUrl, isVip FROM watchPartyMembers WHERE partyId=? AND uid=?');
                $m->bind_param('is', $partyId, $uid);
                $m->execute();
                $member = $m->get_result()->fetch_assoc();
                $m->close();
                endPartyInternal(
                    $partyId, $uid,
                    $member['displayName'] ?? 'Host',
                    $member['photoUrl'] ?? null,
                    (int)($member['isVip'] ?? 0)
                );
            }

            invalidateListCache();
            out(partyJson(partyRow($partyId), true));
        }

        case 'message': {
            $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
            if ($partyId <= 0) fail(400, 'partyId is required');

            $stmt = $connection->prepare('SELECT status FROM watchParties WHERE id=?');
            $stmt->bind_param('i', $partyId);
            $stmt->execute();
            $party = $stmt->get_result()->fetch_assoc();
            $stmt->close();
            if (!$party) fail(404, 'Party not found.');
            if ($party['status'] !== 'live') fail(410, 'This party has ended.');

            $m = $connection->prepare('SELECT displayName, photoUrl FROM watchPartyMembers WHERE partyId=? AND uid=?');
            $m->bind_param('is', $partyId, $uid);
            $m->execute();
            $member = $m->get_result()->fetch_assoc();
            $m->close();
            if (!$member) fail(403, 'You must be a member of this party.');

            $body = partyCleanText($input['body'] ?? $input['text'] ?? '');
            $len = partyStrLen($body);
            if ($len < 1) fail(400, 'message body is required');
            if ($len > 500) fail(400, 'message must be 500 characters or fewer');

            // Rate limit: 1 message per 2s per uid per party. Check-then-insert
            // is not atomic on its own, so it runs inside a per-uid+partyId
            // named lock (fix round 1) -- two genuinely concurrent requests
            // from the same uid+party would otherwise both pass the SELECT
            // before either INSERT landed, bypassing the throttle entirely on
            // this plain-uid public endpoint. DATETIME (not DATETIME(3))
            // precision on createdAt, matching the schema — this is a coarse
            // chat throttle, not a billing clock.
            $lockName = acquireMessageLock($uid, $partyId);

            $rl = $connection->prepare("SELECT 1 FROM watchPartyMessages
                WHERE partyId=? AND uid=? AND kind='user' AND createdAt > NOW() - INTERVAL 2 SECOND LIMIT 1");
            $rl->bind_param('is', $partyId, $uid);
            $rl->execute();
            $tooSoon = $rl->get_result()->fetch_assoc();
            $rl->close();
            if ($tooSoon) { releaseMessageLock($lockName); fail(429, 'slow down'); }

            // Denormalized author fields come from the member row (the
            // identity anchored at join time), not fresh client-declared
            // displayName/photoUrl — a client re-declaring a different name
            // on every message would let one uid impersonate several chat
            // identities inside the same room. isVip is still derived fresh
            // (proUntil can change mid-session; the member row's isVip is
            // only a join-time snapshot).
            $isVipInt = partyIsVip($uid) ? 1 : 0;
            $ins = $connection->prepare("INSERT INTO watchPartyMessages
                (partyId, uid, displayName, photoUrl, isVip, kind, body, createdAt)
                VALUES (?,?,?,?,?, 'user', ?, NOW())");
            $ins->bind_param('isssis', $partyId, $uid, $member['displayName'], $member['photoUrl'], $isVipInt, $body);
            $ins->execute();
            $messageId = $ins->insert_id;
            $ins->close();

            releaseMessageLock($lockName);

            nudge($partyId, 'chat');
            out(['id' => (int)$messageId]);
        }

        case 'poll': {
            $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
            if ($partyId <= 0) fail(400, 'partyId is required');

            // At most once per request, and before this uid's own heartbeat
            // is written below — otherwise a straggler polling a party that
            // has sat silent for 10+ minutes would revive it via their own
            // heartbeat instead of correctly landing on youWereRemoved:false,
            // status:'ended'.
            lazyExpire();

            $stmt = $connection->prepare('SELECT id, hostUid, status, episodePath, animeTitle, detailUrl, posterUrl,
                hostPlayheadSeconds, hostPaused, hostStateAt,
                TIMESTAMPDIFF(SECOND, hostStateAt, NOW()) AS hostAgeSeconds
                FROM watchParties WHERE id=?');
            $stmt->bind_param('i', $partyId);
            $stmt->execute();
            $party = $stmt->get_result()->fetch_assoc();
            $stmt->close();
            if (!$party) fail(404, 'Party not found.');

            $mem = $connection->prepare('SELECT 1 FROM watchPartyMembers WHERE partyId=? AND uid=?');
            $mem->bind_param('is', $partyId, $uid);
            $mem->execute();
            $isMember = (bool)$mem->get_result()->fetch_assoc();
            $mem->close();

            // Non-member or banned (a ban always implies no membership row —
            // `kick`/`ban` both delete it) — locked response shape, empty
            // lists, current party status.
            if (!$isMember) {
                out(['status' => $party['status'], 'youWereRemoved' => true, 'members' => [], 'messages' => []]);
            }

            // Heartbeat: lastSeenAt always; playheadSeconds only when the
            // caller actually sent one (int cast, per the contract).
            $hasPlayhead = isset($input['playheadSeconds']) && $input['playheadSeconds'] !== '' && $input['playheadSeconds'] !== null;
            if ($hasPlayhead) {
                $playhead = (int)$input['playheadSeconds'];
                $u = $connection->prepare('UPDATE watchPartyMembers SET lastSeenAt=NOW(), playheadSeconds=? WHERE partyId=? AND uid=?');
                $u->bind_param('iis', $playhead, $partyId, $uid);
            } else {
                $u = $connection->prepare('UPDATE watchPartyMembers SET lastSeenAt=NOW() WHERE partyId=? AND uid=?');
                $u->bind_param('is', $partyId, $uid);
            }
            $u->execute();
            $u->close();

            // ---- Host state (host only). Every host poll stores time + paused;
            // an episode change is VIP-only and announces itself to the room.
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
                    $hm = $connection->prepare('SELECT displayName, photoUrl, isVip FROM watchPartyMembers WHERE partyId=? AND uid=?');
                    $hm->bind_param('is', $partyId, $uid); $hm->execute(); $host = $hm->get_result()->fetch_assoc(); $hm->close();
                    $hostName = $host['displayName'] ?? 'Host';
                    insertSystemMessage($partyId, $uid, $hostName, $host['photoUrl'] ?? null, (int)($host['isVip'] ?? 0),
                        $hostName . ' moved to ' . partyEpisodeLabel($newPath));
                    invalidateListCache();
                    nudge($partyId, 'episode');
                    $party['episodePath'] = $newPath; $party['animeTitle'] = $animeTitle;
                    $party['detailUrl'] = $detailUrl; $party['posterUrl'] = $posterUrl;
                } else {
                    $hs = $connection->prepare('UPDATE watchParties SET hostPlayheadSeconds=?, hostPaused=?, hostStateAt=NOW() WHERE id=?');
                    $hs->bind_param('iii', $hostPlayhead, $hostPaused, $partyId);
                    $hs->execute(); $hs->close();
                }
                $party['hostPlayheadSeconds'] = $hostPlayhead; $party['hostPaused'] = $hostPaused;
                $party['hostStateAt'] = 'now'; $party['hostAgeSeconds'] = 0;
            }

            $mres = $connection->prepare("SELECT uid, displayName, photoUrl, isVip, playheadSeconds,
                TIMESTAMPDIFF(SECOND, lastSeenAt, NOW()) AS lastSeenAgoSeconds
                FROM watchPartyMembers WHERE partyId=? ORDER BY joinedAt");
            $mres->bind_param('i', $partyId);
            $mres->execute();
            $mres_result = $mres->get_result();
            $members = [];
            while ($row = $mres_result->fetch_assoc()) {
                $members[] = [
                    'uid' => $row['uid'],
                    'displayName' => $row['displayName'],
                    'photoUrl' => $row['photoUrl'],
                    'isVip' => (bool)$row['isVip'],
                    'isHost' => $row['uid'] === $party['hostUid'],
                    'playheadSeconds' => $row['playheadSeconds'] !== null ? (int)$row['playheadSeconds'] : null,
                    'lastSeenAgoSeconds' => (int)$row['lastSeenAgoSeconds'],
                ];
            }
            $mres->close();

            $afterId = (int)($input['afterId'] ?? 0);
            $msgs = $connection->prepare('SELECT id, uid, displayName, photoUrl, isVip, kind, body
                FROM watchPartyMessages WHERE partyId=? AND id > ? ORDER BY id LIMIT 100');
            $msgs->bind_param('ii', $partyId, $afterId);
            $msgs->execute();
            $msgs_result = $msgs->get_result();
            $messages = [];
            while ($row = $msgs_result->fetch_assoc()) {
                $messages[] = [
                    'id' => (int)$row['id'],
                    'uid' => $row['uid'],
                    'displayName' => $row['displayName'],
                    'photoUrl' => $row['photoUrl'],
                    'isVip' => (bool)$row['isVip'],
                    'kind' => $row['kind'],
                    'body' => $row['body'],
                ];
            }
            $msgs->close();

            out([
                'status' => $party['status'], 'youWereRemoved' => false, 'members' => $members, 'messages' => $messages,
                'host' => [
                    'episodePath' => $party['episodePath'],
                    'animeTitle' => $party['animeTitle'],
                    'detailUrl' => $party['detailUrl'],
                    'posterUrl' => $party['posterUrl'],
                    'playheadSeconds' => $party['hostPlayheadSeconds'] !== null ? (int)$party['hostPlayheadSeconds'] : null,
                    'paused' => (bool)$party['hostPaused'],
                    'ageSeconds' => $party['hostStateAt'] !== null ? (int)$party['hostAgeSeconds'] : null,
                ],
            ]);
        }

        case 'kick':
        case 'ban': {
            $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
            if ($partyId <= 0) fail(400, 'partyId is required');
            $targetUid = is_string($input['targetUid'] ?? null) ? trim($input['targetUid']) : '';
            if ($targetUid === '') fail(400, 'targetUid is required');

            $stmt = $connection->prepare('SELECT * FROM watchParties WHERE id=?');
            $stmt->bind_param('i', $partyId);
            $stmt->execute();
            $party = $stmt->get_result()->fetch_assoc();
            $stmt->close();
            if (!$party) fail(404, 'Party not found.');

            assertHostAuthority($party, $uid, $targetUid);

            if ($action === 'ban') {
                // The ban row is the thing that matters and must be written
                // unconditionally — a target who already left, or was just
                // kicked, must still end up banned. Membership removal below
                // is then just a best-effort cleanup on top, a no-op when
                // there's nothing left to remove.
                $b = $connection->prepare('INSERT IGNORE INTO watchPartyBans (partyId, uid, bannedAt) VALUES (?,?,NOW())');
                $b->bind_param('is', $partyId, $targetUid);
                $b->execute();
                $b->close();
                removeMemberIfPresent($partyId, $targetUid);
            } else {
                // kick requires the target to currently be a member.
                $member = removeMemberIfPresent($partyId, $targetUid);
                if (!$member) fail(404, 'Member not found.');
            }

            out(['ok' => true]);
        }

        case 'report': {
            $partyId = (int)($input['partyId'] ?? $input['id'] ?? 0);
            if ($partyId <= 0) fail(400, 'partyId is required');

            $mem = $connection->prepare('SELECT 1 FROM watchPartyMembers WHERE partyId=? AND uid=?');
            $mem->bind_param('is', $partyId, $uid);
            $mem->execute();
            $isMember = (bool)$mem->get_result()->fetch_assoc();
            $mem->close();
            if (!$isMember) fail(403, 'You must be a member of this party.');

            $messageId = null;
            if (isset($input['messageId']) && $input['messageId'] !== '' && $input['messageId'] !== null) {
                $candidate = (int)$input['messageId'];
                if ($candidate > 0) $messageId = $candidate;
            }

            $reportedUidRaw = is_string($input['reportedUid'] ?? null) ? trim($input['reportedUid']) : '';
            $reportedUid = '';
            if ($reportedUidRaw !== '') {
                // Fix round 1: bound and scope the explicit-reportedUid path.
                // Without this, any signed-in caller could log an arbitrary
                // uid string -- with zero connection to this party -- into
                // the moderation table, making the log meaningless. Accepted
                // only when that uid has an actual footprint here: a current
                // member, someone this party has already banned, or the
                // author of some message in this room.
                if (partyStrLen($reportedUidRaw) > 64) fail(400, 'reportedUid is invalid');
                $chk = $connection->prepare('SELECT 1 FROM watchPartyMembers WHERE partyId=? AND uid=?
                    UNION SELECT 1 FROM watchPartyBans WHERE partyId=? AND uid=?
                    UNION SELECT 1 FROM watchPartyMessages WHERE partyId=? AND uid=? LIMIT 1');
                $chk->bind_param('isisis', $partyId, $reportedUidRaw, $partyId, $reportedUidRaw, $partyId, $reportedUidRaw);
                $chk->execute();
                $inParty = (bool)$chk->get_result()->fetch_assoc();
                $chk->close();
                if (!$inParty) fail(400, 'reportedUid is not part of this party');
                $reportedUid = $reportedUidRaw;
            } elseif ($messageId !== null) {
                // reportedUid wasn't sent explicitly — resolve it from the
                // message being reported, scoped to this party so a
                // messageId from a different party can't leak its author.
                // Inherently already scoped (the row only exists if it's
                // really this party's message), no extra check needed.
                $rm = $connection->prepare('SELECT uid FROM watchPartyMessages WHERE id=? AND partyId=?');
                $rm->bind_param('ii', $messageId, $partyId);
                $rm->execute();
                $row = $rm->get_result()->fetch_assoc();
                $rm->close();
                if ($row) $reportedUid = $row['uid'];
            }
            if ($reportedUid === '') fail(400, 'reportedUid or a valid messageId is required');

            // No dedicated watch-party moderation table existed to reuse —
            // the comment system's `commentReportsHindi` is keyed on
            // commentId, a wholly different id space from
            // watchPartyMessages.id, so pointing party reports at it would
            // silently misattribute reports to unrelated comments the moment
            // the ids happened to collide. New additive table instead,
            // exactly the brief's fallback schema (see watch_party_schema.sql).
            $ins = $connection->prepare('INSERT INTO watchPartyReports (partyId, messageId, reportedUid, reporterUid, createdAt) VALUES (?,?,?,?,NOW())');
            $ins->bind_param('iiss', $partyId, $messageId, $reportedUid, $uid);
            $ins->execute();
            $ins->close();

            out(['ok' => true]);
        }

        default:
            fail(400, 'unknown action');
    }
} catch (Throwable $e) {
    error_log('[party.php] ' . $action . ' failed: ' . $e->getMessage());
    fail(500, 'Something went wrong. Try again.');
}
