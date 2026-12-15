<?php
/**
 * settings.php — Pro / Ad-free admin panel for NooN Hindi Anime.
 *
 * Password-gated (admin_config.php). Lets an admin grant an account "ad-free
 * until <date>" by setting userTableHindi.proUntil. index.php::getUserDetails
 * derives showAds=0 while proUntil is today-or-later, so ads auto-resume after.
 *
 * Not public-facing; noindex + no-cache. All queries use prepared statements.
 */

session_start();
header('X-Robots-Tag: noindex, nofollow', true);
header('Cache-Control: no-store, no-cache, must-revalidate');
header('Referrer-Policy: no-referrer');

require_once __DIR__ . '/admin_config.php';

// ── CSRF token ──────────────────────────────────────────────────────────────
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

// ── Auth ────────────────────────────────────────────────────────────────────
$loginError = '';
if (isset($_POST['action']) && $_POST['action'] === 'login') {
    if (isset($_POST['password']) && hash_equals(ADMIN_PANEL_PASSWORD, $_POST['password'])) {
        session_regenerate_id(true);
        $_SESSION['admin_authed'] = true;
    } else {
        usleep(600000); // slow down brute force
        $loginError = 'Wrong password.';
    }
}
if (isset($_GET['logout'])) {
    $_SESSION = [];
    session_destroy();
    header('Location: settings.php');
    exit;
}
$authed = !empty($_SESSION['admin_authed']);

// ── Page shell ──────────────────────────────────────────────────────────────
function page_head($title) {
    echo '<!doctype html><html lang="en"><head><meta charset="utf-8">';
    echo '<meta name="viewport" content="width=device-width, initial-scale=1">';
    echo '<meta name="robots" content="noindex,nofollow">';
    echo '<title>' . h($title) . '</title><style>';
    echo 'body{font-family:system-ui,Segoe UI,Roboto,sans-serif;background:#0f1116;color:#e6e6e6;margin:0;padding:24px}';
    echo '.card{max-width:820px;margin:0 auto;background:#171a21;border:1px solid #262b36;border-radius:12px;padding:22px}';
    echo 'h1{font-size:20px;margin:0 0 4px}.muted{color:#93a0b4;font-size:13px}';
    echo 'input,button{font-size:15px;padding:10px 12px;border-radius:8px;border:1px solid #333b49;background:#0f1116;color:#e6e6e6}';
    echo 'button{background:#e5406a;border-color:#e5406a;color:#fff;cursor:pointer;font-weight:600}';
    echo 'button.sec{background:#232a36;border-color:#333b49}';
    echo 'label{display:block;margin:10px 0 4px;font-size:13px;color:#b9c2d0}';
    echo 'table{width:100%;border-collapse:collapse;margin-top:14px}';
    echo 'td,th{padding:9px 10px;border-bottom:1px solid #262b36;text-align:left;font-size:14px;vertical-align:top}';
    echo '.pill{display:inline-block;padding:2px 9px;border-radius:20px;font-size:12px;font-weight:600}';
    echo '.on{background:#0e3d2a;color:#43d391}.off{background:#3d1420;color:#f0819c}';
    echo '.row{display:flex;gap:10px;flex-wrap:wrap;align-items:end}.grow{flex:1;min-width:180px}';
    echo '.note{background:#12202e;border:1px solid #1c3448;color:#9fd0f0;padding:10px 12px;border-radius:8px;margin:12px 0;font-size:13px}';
    echo '.err{background:#3a1620;border:1px solid #5a2233;color:#f0a;padding:10px 12px;border-radius:8px;margin:12px 0}';
    echo '.ok{background:#12291d;border:1px solid #1e4633;color:#57e39a;padding:10px 12px;border-radius:8px;margin:12px 0}';
    echo 'a{color:#7db6ff}</style></head><body><div class="card">';
}
function page_foot() { echo '</div></body></html>'; }

if (!$authed) {
    page_head('Admin Login');
    echo '<h1>NooN Hindi — Admin</h1><p class="muted">Pro / ad-free control panel.</p>';
    if ($loginError) echo '<div class="err">' . h($loginError) . '</div>';
    echo '<form method="post">' . csrf_field();
    echo '<input type="hidden" name="action" value="login">';
    echo '<label>Password</label><input type="password" name="password" autofocus style="width:100%;box-sizing:border-box">';
    echo '<div style="margin-top:14px"><button type="submit">Sign in</button></div></form>';
    page_foot();
    exit;
}

// ── Authenticated: DB actions ───────────────────────────────────────────────
require_once __DIR__ . '/configuration.php'; // provides $connection
$flash = '';
$flashClass = 'ok';

if ($_SERVER['REQUEST_METHOD'] === 'POST' && isset($_POST['action']) && $_POST['action'] !== 'login') {
    if (!csrf_ok()) {
        $flash = 'Session expired, try again.'; $flashClass = 'err';
    } else {
        $uid = trim($_POST['uid'] ?? '');
        if ($_POST['action'] === 'setpro' && $uid !== '') {
            $date = trim($_POST['proUntil'] ?? '');
            if (!preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) {
                $flash = 'Pick a valid date.'; $flashClass = 'err';
            } else {
                $stmt = $connection->prepare('UPDATE userTableHindi SET proUntil = ? WHERE uid = ?');
                $stmt->bind_param('ss', $date, $uid);
                $stmt->execute();
                $flash = $stmt->affected_rows >= 0
                    ? "Ad-free set until $date for this account."
                    : 'No change.';
                $stmt->close();
            }
        } elseif ($_POST['action'] === 'removepro' && $uid !== '') {
            $stmt = $connection->prepare('UPDATE userTableHindi SET proUntil = NULL WHERE uid = ?');
            $stmt->bind_param('s', $uid);
            $stmt->execute();
            $flash = 'Pro removed — ads will resume for this account.';
            $stmt->close();
        }
    }
}

// Search
$query = trim($_GET['q'] ?? ($_POST['q'] ?? ''));
$users = [];
if ($query !== '') {
    $like = '%' . $query . '%';
    $stmt = $connection->prepare(
        'SELECT uid, email, coins, showAds, proUntil, updatedAt
         FROM userTableHindi WHERE email LIKE ? OR uid = ? ORDER BY updatedAt DESC LIMIT 25');
    $stmt->bind_param('ss', $like, $query);
    $stmt->execute();
    $res = $stmt->get_result();
    while ($r = $res->fetch_assoc()) $users[] = $r;
    $stmt->close();
}

// Recent users (shown when no search)
$recent = [];
if ($query === '') {
    $res = $connection->query(
        'SELECT uid, email, coins, showAds, proUntil, updatedAt
         FROM userTableHindi ORDER BY updatedAt DESC LIMIT 15');
    if ($res) while ($r = $res->fetch_assoc()) $recent[] = $r;
}

$today = date('Y-m-d');
function render_rows($rows, $today) {
    echo '<table><tr><th>Email / UID</th><th>Coins</th><th>Ads</th><th>Ad-free until</th><th>Set</th></tr>';
    foreach ($rows as $u) {
        $proUntil = $u['proUntil'] ?? null;
        $adFree = (!empty($proUntil) && $proUntil >= $today);
        echo '<tr><td><strong>' . h($u['email'] ?: '(no email)') . '</strong><br><span class="muted">' . h($u['uid']) . '</span></td>';
        echo '<td>' . (int)$u['coins'] . '</td>';
        echo '<td>' . ($adFree ? '<span class="pill off">OFF (pro)</span>' : '<span class="pill on">ON</span>') . '</td>';
        echo '<td>' . ($proUntil ? h($proUntil) : '<span class="muted">—</span>') . '</td>';
        echo '<td><form method="post" class="row" style="gap:6px">' . csrf_field();
        echo '<input type="hidden" name="uid" value="' . h($u['uid']) . '">';
        echo '<input type="date" name="proUntil" value="' . h($proUntil ?: '') . '">';
        echo '<button type="submit" name="action" value="setpro">Save</button>';
        if ($adFree) echo '<button type="submit" name="action" value="removepro" class="sec">Remove</button>';
        echo '</form></td></tr>';
    }
    echo '</table>';
}

page_head('Pro / Ad-free Admin');
echo '<div class="row"><div class="grow"><h1>Pro / Ad-free Admin</h1>';
echo '<p class="muted">Set an account ad-free until a date. Ads auto-resume after it passes. Today: ' . h($today) . '</p></div>';
echo '<div><a href="settings.php?logout=1"><button type="button" class="sec">Log out</button></a></div></div>';

if ($flash) echo '<div class="' . $flashClass . '">' . h($flash) . '</div>';

echo '<form method="get" class="row"><div class="grow"><label>Find account by email (or exact UID)</label>';
echo '<input type="text" name="q" value="' . h($query) . '" placeholder="user@example.com" style="width:100%;box-sizing:border-box"></div>';
echo '<div><button type="submit">Search</button></div></form>';

if ($query !== '') {
    if ($users) {
        echo '<div class="muted" style="margin-top:12px">' . count($users) . ' match(es) for “' . h($query) . '”.</div>';
        render_rows($users, $today);
    } else {
        echo '<div class="note">No account found for “' . h($query) . '”. The user must have opened the app while signed in at least once.</div>';
    }
} else {
    echo '<h3 style="margin-top:22px">Recent accounts</h3>';
    if ($recent) render_rows($recent, $today);
    else echo '<div class="note">No user accounts yet.</div>';
}

page_foot();
$connection->close();
