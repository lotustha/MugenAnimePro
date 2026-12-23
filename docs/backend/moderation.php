<?php
/**
 * Comment moderation queue — hindianime.mugenstream.fun
 *
 * Google Play requires an app hosting user-generated content to provide a
 * moderation path, not only in-app reporting. Auto-hide at three reports buys
 * time; this page is where a human actually decides.
 *
 * Deliberately a separate file from settings.php: that page grants ad-free
 * access and is the one thing here that must not break. This reuses its session
 * (sign in at settings.php first) so there is a single password to manage.
 */
session_start();
header('X-Robots-Tag: noindex, nofollow', true);
header('Cache-Control: no-store');

require_once __DIR__ . '/admin_config.php';
require_once __DIR__ . '/configuration.php';

if (empty($_SESSION['admin_authed'])) {
    header('Location: settings.php');
    exit;
}

if (empty($_SESSION['csrf'])) {
    $_SESSION['csrf'] = bin2hex(random_bytes(16));
}
function csrf_field() {
    return '<input type="hidden" name="csrf" value="' . htmlspecialchars($_SESSION['csrf']) . '">';
}
function csrf_ok() {
    return isset($_POST['csrf']) && hash_equals($_SESSION['csrf'], $_POST['csrf']);
}
function h($s) { return htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8'); }

$flash = ''; $flashClass = 'ok';

// Every destructive action is written to an audit table. A moderation tool with
// no record of who removed what is not a moderation tool — it is just a delete
// button, and it cannot answer an appeal or a Play review.
$connection->query("CREATE TABLE IF NOT EXISTS `adminAuditHindi` (
    `id` BIGINT NOT NULL AUTO_INCREMENT,
    `action` VARCHAR(32) NOT NULL,
    `subject` VARCHAR(191) NOT NULL,
    `detail` VARCHAR(500) NULL,
    `at` DATETIME NOT NULL,
    PRIMARY KEY (`id`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4");

$connection->query("CREATE TABLE IF NOT EXISTS `commentBansHindi` (
    `uid` VARCHAR(128) NOT NULL,
    `reason` VARCHAR(191) NULL,
    `bannedAt` DATETIME NOT NULL,
    PRIMARY KEY (`uid`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4");

function audit($action, $subject, $detail = null) {
    global $connection;
    $stmt = $connection->prepare("INSERT INTO `adminAuditHindi` (action, subject, detail, at) VALUES (?,?,?,NOW())");
    $stmt->bind_param('sss', $action, $subject, $detail);
    $stmt->execute();
    $stmt->close();
}

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (!csrf_ok()) {
        $flash = 'Session expired, try again.'; $flashClass = 'err';
    } else {
        $action = $_POST['action'] ?? '';
        $commentId = (int)($_POST['commentId'] ?? 0);
        $uid = trim($_POST['uid'] ?? '');

        if ($action === 'remove' && $commentId > 0) {
            $stmt = $connection->prepare("DELETE FROM `commentsHindi` WHERE id = ?");
            $stmt->bind_param('i', $commentId);
            $stmt->execute();
            $stmt->close();
            audit('comment_remove', (string)$commentId);
            $flash = "Comment #$commentId removed.";
        } elseif ($action === 'restore' && $commentId > 0) {
            // Reports are cleared with the restore, otherwise the comment is
            // already at the threshold and the next single report re-hides it.
            $stmt = $connection->prepare("UPDATE `commentsHindi` SET status='visible', reportCount=0 WHERE id = ?");
            $stmt->bind_param('i', $commentId);
            $stmt->execute();
            $stmt->close();
            $stmt = $connection->prepare("DELETE FROM `commentReportsHindi` WHERE commentId = ?");
            $stmt->bind_param('i', $commentId);
            $stmt->execute();
            $stmt->close();
            audit('comment_restore', (string)$commentId);
            $flash = "Comment #$commentId restored and its reports cleared.";
        } elseif ($action === 'ban' && $uid !== '') {
            // PCRE rather than mb_substr. Written when this server had no
            // mbstring (installed 2026-08-18), and kept: an admin reason may
            // well be typed in Hindi, where byte truncation could split a
            // character and store invalid UTF-8, and relying on PCRE alone
            // means this survives losing the extension in a PHP rebuild.
            $reason = trim($_POST['reason'] ?? 'repeated violations');
            $chars = preg_split('//u', $reason, -1, PREG_SPLIT_NO_EMPTY);
            if ($chars !== false) $reason = implode('', array_slice($chars, 0, 191));
            $stmt = $connection->prepare("INSERT INTO `commentBansHindi` (uid, reason, bannedAt) VALUES (?,?,NOW())
                ON DUPLICATE KEY UPDATE reason = VALUES(reason), bannedAt = NOW()");
            $stmt->bind_param('ss', $uid, $reason);
            $stmt->execute();
            $stmt->close();
            // Their existing comments go too. Banning someone while leaving the
            // content that got them banned in place helps nobody.
            $stmt = $connection->prepare("DELETE FROM `commentsHindi` WHERE uid = ?");
            $stmt->bind_param('s', $uid);
            $stmt->execute();
            $removed = $stmt->affected_rows;
            $stmt->close();
            audit('user_ban', $uid, $reason);
            $flash = "Account banned from commenting; $removed of their comments removed.";
        } elseif ($action === 'unban' && $uid !== '') {
            $stmt = $connection->prepare("DELETE FROM `commentBansHindi` WHERE uid = ?");
            $stmt->bind_param('s', $uid);
            $stmt->execute();
            $stmt->close();
            audit('user_unban', $uid);
            $flash = 'Ban lifted.';
        }
    }
}

// Queue: hidden first (they are already invisible and waiting on a decision),
// then anything reported but still public.
$queue = [];
$res = $connection->query(
    "SELECT c.id, c.uid, c.displayName, c.body, c.targetType, c.targetId, c.status,
            c.reportCount, c.createdAt,
            (SELECT GROUP_CONCAT(r.reason SEPARATOR ', ') FROM `commentReportsHindi` r WHERE r.commentId = c.id) AS reasons
     FROM `commentsHindi` c
     WHERE c.status = 'hidden' OR c.reportCount > 0
     ORDER BY (c.status = 'hidden') DESC, c.reportCount DESC, c.id DESC
     LIMIT 100");
if ($res) while ($r = $res->fetch_assoc()) $queue[] = $r;

$bans = [];
$res = $connection->query("SELECT uid, reason, bannedAt FROM `commentBansHindi` ORDER BY bannedAt DESC LIMIT 25");
if ($res) while ($r = $res->fetch_assoc()) $bans[] = $r;

$stats = ['total' => 0, 'hidden' => 0];
$r = $connection->query("SELECT COUNT(*) c FROM `commentsHindi`");
if ($r) $stats['total'] = (int)$r->fetch_assoc()['c'];
$r = $connection->query("SELECT COUNT(*) c FROM `commentsHindi` WHERE status='hidden'");
if ($r) $stats['hidden'] = (int)$r->fetch_assoc()['c'];
?>
<!doctype html>
<html><head><meta charset="utf-8"><meta name="robots" content="noindex,nofollow">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Comment moderation</title>
<style>
body{background:#111;color:#eee;font:14px/1.5 system-ui,sans-serif;margin:0;padding:20px}
.wrap{max-width:1000px;margin:0 auto}
h1{color:#00bcd4;font-size:20px}
h2{color:#00bcd4;font-size:16px;margin-top:28px}
.muted{color:#888;font-size:12px}
.flash{padding:10px;border-radius:6px;margin:12px 0}
.ok{background:#123d2a;color:#7fe0b0}.err{background:#4a1d1d;color:#ffb3b3}
table{width:100%;border-collapse:collapse;margin-top:10px}
th,td{padding:8px;border-bottom:1px solid #262626;text-align:left;vertical-align:top}
th{color:#999;font-size:12px;text-transform:uppercase;letter-spacing:.05em}
.body{white-space:pre-wrap;word-break:break-word;max-width:380px}
.pill{display:inline-block;padding:2px 8px;border-radius:10px;font-size:11px}
.hidden{background:#4a1d1d;color:#ffb3b3}.live{background:#123d2a;color:#7fe0b0}
button{background:#00bcd4;color:#000;border:0;border-radius:5px;padding:6px 10px;font-weight:600;cursor:pointer}
button.danger{background:#ff5252;color:#fff}
button.ghost{background:#333;color:#ddd}
form.inline{display:inline}
a{color:#00bcd4}
</style></head><body><div class="wrap">
<h1>Comment moderation</h1>
<p class="muted"><?= $stats['total'] ?> comments total · <?= $stats['hidden'] ?> auto-hidden awaiting review · <a href="settings.php">back to settings</a></p>
<?php if ($flash): ?><div class="flash <?= $flashClass ?>"><?= h($flash) ?></div><?php endif; ?>

<h2>Queue</h2>
<?php if (!$queue): ?>
<p class="muted">Nothing reported. Comments auto-hide once three different accounts report them.</p>
<?php else: ?>
<table>
<tr><th>Comment</th><th>Author</th><th>Where</th><th>Reports</th><th>Actions</th></tr>
<?php foreach ($queue as $c): ?>
<tr>
  <td>
    <span class="pill <?= $c['status'] === 'hidden' ? 'hidden' : 'live' ?>"><?= h($c['status']) ?></span>
    #<?= (int)$c['id'] ?>
    <div class="body"><?= h($c['body']) ?></div>
    <span class="muted"><?= h($c['createdAt']) ?></span>
  </td>
  <td><?= h($c['displayName']) ?><br><span class="muted"><?= h($c['uid']) ?></span></td>
  <td class="muted"><?= h($c['targetType']) ?><br><?= h($c['targetId']) ?></td>
  <td><?= (int)$c['reportCount'] ?><br><span class="muted"><?= h($c['reasons'] ?? '') ?></span></td>
  <td>
    <form method="post" class="inline"><?= csrf_field() ?>
      <input type="hidden" name="commentId" value="<?= (int)$c['id'] ?>">
      <button class="danger" name="action" value="remove">Remove</button>
    </form>
    <form method="post" class="inline"><?= csrf_field() ?>
      <input type="hidden" name="commentId" value="<?= (int)$c['id'] ?>">
      <button class="ghost" name="action" value="restore">Restore</button>
    </form>
    <form method="post" class="inline" onsubmit="return confirm('Ban this account from commenting and delete all their comments?')">
      <?= csrf_field() ?>
      <input type="hidden" name="uid" value="<?= h($c['uid']) ?>">
      <button class="danger" name="action" value="ban">Ban author</button>
    </form>
  </td>
</tr>
<?php endforeach; ?>
</table>
<?php endif; ?>

<h2>Banned from commenting</h2>
<?php if (!$bans): ?>
<p class="muted">Nobody is banned.</p>
<?php else: ?>
<table>
<tr><th>UID</th><th>Reason</th><th>Since</th><th></th></tr>
<?php foreach ($bans as $b): ?>
<tr>
  <td class="muted"><?= h($b['uid']) ?></td>
  <td><?= h($b['reason']) ?></td>
  <td class="muted"><?= h($b['bannedAt']) ?></td>
  <td><form method="post" class="inline"><?= csrf_field() ?>
    <input type="hidden" name="uid" value="<?= h($b['uid']) ?>">
    <button class="ghost" name="action" value="unban">Unban</button>
  </form></td>
</tr>
<?php endforeach; ?>
</table>
<?php endif; ?>
</div></body></html>
<?php $connection->close(); ?>
