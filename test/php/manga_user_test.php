<?php
// Pure-helper tests for manga_user.php. No MySQL, no network.
// Run: php test/php/manga_user_test.php   (exit code 0 = pass)

$tmpCache = sys_get_temp_dir() . '/manga_user_test_' . getmypid();
define('MANGA_CACHE_DIR', $tmpCache);
require_once __DIR__ . '/../../manga_user.php';

$failures = 0;
$passes = 0;

function check(string $name, bool $ok, $detail = null): void {
    global $failures, $passes;
    if ($ok) {
        $passes++;
        return;
    }
    $failures++;
    echo "FAIL: $name\n";
    if ($detail !== null) echo '  got: ' . var_export($detail, true) . "\n";
}

// --- Streak ---------------------------------------------------------------
$s = mangaStreakFromDays(['2026-11-28', '2026-11-29', '2026-11-30', '2026-12-01'], '2026-12-01');
check('4-day run ending today: current 4', $s['current'] === 4, $s);
check('4-day run ending today: todayDone', $s['todayDone'] === true, $s);
check('4-day run ending today: best 4', $s['best'] === 4, $s);

$s = mangaStreakFromDays(['2026-11-28', '2026-11-30'], '2026-12-01');
check('gap, yesterday read: current 1 (still alive)', $s['current'] === 1, $s);
check('gap, yesterday read: todayDone false', $s['todayDone'] === false, $s);
check('gap: best 1', $s['best'] === 1, $s);

$s = mangaStreakFromDays(['2026-11-01', '2026-11-02', '2026-11-03', '2026-11-29'], '2026-12-01');
check('last read 2 days ago: current 0', $s['current'] === 0, $s);
check('best is the longest run, not the current one', $s['best'] === 3, $s);

$s = mangaStreakFromDays(['2026-12-01', '2026-11-30', '2026-12-01', '2026-11-20', '2026-11-21'], '2026-12-01');
check('unsorted + duplicates: current 2', $s['current'] === 2, $s);
check('unsorted + duplicates: best 2', $s['best'] === 2, $s);

$s = mangaStreakFromDays([], '2026-12-01');
check('no days: all zero', $s === ['current' => 0, 'best' => 0, 'todayDone' => false], $s);

$s = mangaStreakFromDays(['2026-02-28', '2026-03-01'], '2026-03-01');
check('run across a month end', $s['current'] === 2, $s);

// --- Validation -----------------------------------------------------------
check('status on_hold valid', mangaValidReadStatus('on_hold') === true);
check('status reading valid', mangaValidReadStatus('reading') === true);
check('status plan_to_read valid', mangaValidReadStatus('plan_to_read') === true);
check('status completed valid', mangaValidReadStatus('completed') === true);
check('status dropped valid', mangaValidReadStatus('dropped') === true);
check('status watching invalid', mangaValidReadStatus('watching') === false);
check('status non-string invalid', mangaValidReadStatus(1) === false);

check('score 1 valid', mangaValidScore(1) === true);
check('score 10 valid', mangaValidScore(10) === true);
check('score "7" valid', mangaValidScore('7') === true);
check('score 0 rejected', mangaValidScore(0) === false);
check('score 11 rejected', mangaValidScore(11) === false);
check('score 4.5 rejected', mangaValidScore(4.5) === false);
check('score "abc" rejected', mangaValidScore('abc') === false);
check('score true rejected', mangaValidScore(true) === false);

check('uid valid', mangaValidUid('abcXYZ_09-') === true);
check('uid with space invalid', mangaValidUid('ab c') === false);
check('uid empty invalid', mangaValidUid('') === false);

check('slug valid', mangaValidSlug('solo-leveling') === true);
check('slug uppercase invalid', mangaValidSlug('Solo') === false);
check('slug with slash invalid', mangaValidSlug('a/b') === false);

check('chapter id of slug', mangaValidChapterId('solo-leveling', 'solo-leveling/chapter-200') === true);
check('chapter id of another slug', mangaValidChapterId('solo-leveling', 'other/chapter-1') === false);
check('chapter id prefix trick', mangaValidChapterId('solo', 'solo-leveling/chapter-1') === false);
check('chapter id without chapter part', mangaValidChapterId('solo-leveling', 'solo-leveling/') === false);

check('topic for slug', mangaTopicForSlug('solo-leveling') === 'manga_solo_leveling', mangaTopicForSlug('solo-leveling'));

check('iso time', mangaIsoTime('2026-12-01 10:20:30') === date('c', strtotime('2026-12-01 10:20:30')), mangaIsoTime('2026-12-01 10:20:30'));
check('iso time of empty', mangaIsoTime('') === null);

// --- Continue filter ------------------------------------------------------
check('completed final chapter dropped', mangaContinueKeeps(['chapterId' => 's/chapter-9', 'completed' => 1], 's/chapter-9') === false);
check('completed non-final kept', mangaContinueKeeps(['chapterId' => 's/chapter-8', 'completed' => 1], 's/chapter-9') === true);
check('unfinished final kept', mangaContinueKeeps(['chapterId' => 's/chapter-9', 'completed' => 0], 's/chapter-9') === true);
check('unknown newest kept', mangaContinueKeeps(['chapterId' => 's/chapter-9', 'completed' => 1], null) === true);

// --- New-chapter alert pass -----------------------------------------------
$sent = [];
$recorded = [];
$asked = [];
$newest = [
    'first-time' => ['id' => 'first-time/chapter-3', 'number' => '3', 'title' => 'First'],
    'unchanged'  => ['id' => 'unchanged/chapter-5', 'number' => '5', 'title' => 'Same'],
    'changed'    => ['id' => 'changed/chapter-12', 'number' => '12', 'title' => 'Changed'],
    'gone'       => null,
];
$stats = mangaChapterAlertPass(
    ['first-time' => null, 'unchanged' => 'unchanged/chapter-5', 'changed' => 'changed/chapter-11', 'gone' => 'gone/chapter-1'],
    function (string $slug) use ($newest, &$asked) { $asked[] = $slug; return $newest[$slug]; },
    function (string $slug, array $chapter) use (&$sent) { $sent[] = $slug; return true; },
    function (string $slug, string $chapterId) use (&$recorded) { $recorded[$slug] = $chapterId; }
);
check('only the changed slug is sent', $sent === ['changed'], $sent);
check('first sighting recorded without sending', ($recorded['first-time'] ?? null) === 'first-time/chapter-3', $recorded);
check('sent chapter recorded', ($recorded['changed'] ?? null) === 'changed/chapter-12', $recorded);
check('unchanged not rewritten', !isset($recorded['unchanged']), $recorded);
check('unresolvable slug skipped', !isset($recorded['gone']), $recorded);
check('stats', $stats === ['checked' => 4, 'sent' => 1, 'recorded' => 2, 'rateLimited' => false, 'lastChecked' => 'gone'], $stats);

$sent = [];
$recorded = [];
$asked = [];
$stats = mangaChapterAlertPass(
    ['a' => 'a/chapter-1', 'b' => 'b/chapter-1', 'c' => 'c/chapter-1'],
    function (string $slug) use (&$asked) {
        $asked[] = $slug;
        return $slug === 'b' ? false : ['id' => $slug . '/chapter-2', 'number' => '2', 'title' => $slug];
    },
    function (string $slug, array $chapter) use (&$sent) { $sent[] = $slug; return true; },
    function (string $slug, string $chapterId) use (&$recorded) { $recorded[$slug] = $chapterId; }
);
check('429 stops the pass', $asked === ['a', 'b'], $asked);
check('429: slugs before it still sent', $sent === ['a'], $sent);
check('429 flagged', $stats['rateLimited'] === true, $stats);
check('429: cursor stops at the last checked slug', $stats['lastChecked'] === 'a', $stats);

$recorded = [];
$stats = mangaChapterAlertPass(
    ['x' => 'x/chapter-1'],
    function (string $slug) { return ['id' => 'x/chapter-2', 'number' => '2', 'title' => 'X']; },
    function (string $slug, array $chapter) { return false; },
    function (string $slug, string $chapterId) use (&$recorded) { $recorded[$slug] = $chapterId; }
);
check('failed send is not recorded (retried next run)', $recorded === [], $recorded);
check('failed send not counted', $stats['sent'] === 0, $stats);

// --- Cache-only detail read -----------------------------------------------
check('no cached detail -> null', mangaCachedDetail('nothing-here') === null);
mangaCachedFetch('detail', 'cached-one', 1, function () {
    return ['slug' => 'cached-one', 'title' => 'Cached One', 'thumbnail' => 'https://x/t.webp', 'genres' => ['Action'],
            'chapters' => [['id' => 'cached-one/chapter-2'], ['id' => 'cached-one/chapter-1']]];
});
$d = mangaCachedDetail('cached-one');
check('cached detail read', ($d['title'] ?? null) === 'Cached One', $d);
touch(mangaCacheFile('detail', 'cached-one'), time() - 999999);
check('stale cached detail still read', (mangaCachedDetail('cached-one')['title'] ?? null) === 'Cached One');
check('newest chapter id of cached detail', mangaNewestChapterId(mangaCachedDetail('cached-one')) === 'cached-one/chapter-2');
check('newest chapter id of null', mangaNewestChapterId(null) === null);

// --- Cleanup ----------------------------------------------------------------
foreach (glob(MANGA_CACHE_DIR . '/*/*.json') ?: [] as $f) unlink($f);
foreach (glob(MANGA_CACHE_DIR . '/*') ?: [] as $d) is_dir($d) ? rmdir($d) : unlink($d);
@rmdir(MANGA_CACHE_DIR);

echo "$passes passed, $failures failed\n";
exit($failures === 0 ? 0 : 1);
