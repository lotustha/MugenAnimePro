<?php
// Parser + cache tests for manga_scraper.php. Fixtures only -- never the network.
// Run: php test/php/manga_scraper_test.php   (exit code 0 = pass)

$tmpCache = sys_get_temp_dir() . '/manga_scraper_test_' . getmypid();
define('MANGA_CACHE_DIR', $tmpCache);
require_once __DIR__ . '/../../manga_scraper.php';

$fixtures = __DIR__ . '/../fixtures/mangabats/';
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

// --- Listing --------------------------------------------------------------
$newest = file_get_contents($fixtures . 'newest.html');
$cards = mangaParseListing($newest);
check('listing has 24 cards', count($cards) === 24, count($cards));
$c0 = $cards[0] ?? [];
check('card 0 id', ($c0['id'] ?? null) === 'winning-with-drawings', $c0['id'] ?? null);
check('card 0 slug', ($c0['slug'] ?? null) === 'winning-with-drawings', $c0['slug'] ?? null);
check('card 0 title', ($c0['title'] ?? null) === 'Winning With Drawings', $c0['title'] ?? null);
check('card 0 thumbnail', ($c0['thumbnail'] ?? null) === 'https://img-r1.2xstorage.com/thumb/winning-with-drawings.webp', $c0['thumbnail'] ?? null);
check('card 0 status', ($c0['status'] ?? null) === '', $c0['status'] ?? null);
check('card 0 latestChapter', ($c0['latestChapter'] ?? null) === [
    'id' => 'winning-with-drawings/chapter-11',
    'number' => '11',
    'title' => 'Chapter 11 With the Tower at the Center',
], $c0['latestChapter'] ?? null);
check('last page', mangaParseLastPage($newest) === 4084, mangaParseLastPage($newest));
check('no last page link -> 0', mangaParseLastPage('<html><body></body></html>') === 0);

// --- Detail ---------------------------------------------------------------
$detail = mangaParseDetail(file_get_contents($fixtures . 'detail.html'));
check('detail title', ($detail['title'] ?? null) === 'Winning With Drawings', $detail['title'] ?? null);
check('detail title_alter', ($detail['title_alter'] ?? null) === '그림으로 승부', $detail['title_alter'] ?? null);
check('detail status', ($detail['status'] ?? null) === 'Ongoing', $detail['status'] ?? null);
check('detail author', ($detail['author'] ?? null) === 'Wong Wong-i', $detail['author'] ?? null);
check('detail updated', ($detail['updated'] ?? null) === 'Dec-01-2026 01:44:33 PM', $detail['updated'] ?? null);
check('detail views', ($detail['views'] ?? null) === '10,747', $detail['views'] ?? null);
check('detail thumbnail', ($detail['thumbnail'] ?? null) === 'https://img-r1.2xstorage.com/thumb/winning-with-drawings.webp', $detail['thumbnail'] ?? null);
check('detail genres', ($detail['genres'] ?? null) === ['Fantasy', 'Action'], $detail['genres'] ?? null);
check('detail description', strpos($detail['description'] ?? '', 'A world invaded') === 0, $detail['description'] ?? null);
check('detail description drops summary heading', strpos($detail['description'] ?? '', 'summary:') === false);
check('detail type defaults to Manga', ($detail['type'] ?? null) === 'Manga', $detail['type'] ?? null);

// --- Chapter images -------------------------------------------------------
$chapterHtml = file_get_contents($fixtures . 'chapter.html');
$images = mangaParseChapterImages($chapterHtml);
check('chapter image 0', ($images[0] ?? null) === 'https://img-r1.2xstorage.com/winning-with-drawings/11/0.webp', $images[0] ?? null);
check('chapter image 1 in order', ($images[1] ?? null) === 'https://img-r1.2xstorage.com/winning-with-drawings/11/1.webp', $images[1] ?? null);
check('chapter title', mangaParseChapterTitle($chapterHtml) === 'Winning With Drawings: Chapter 11 With the Tower at the Center', mangaParseChapterTitle($chapterHtml));

// --- Chapters API ---------------------------------------------------------
$api = json_decode(file_get_contents($fixtures . 'chapters_api.json'), true);
$chapters = mangaMapChapters($api, 'solo-leveling');
check('chapters count', count($chapters) === 100, count($chapters));
check('chapter 0 mapped', ($chapters[0] ?? null) === [
    'id' => 'solo-leveling/chapter-200',
    'number' => '200',
    'number_float' => 200.0,
    'title' => 'Chapter 200',
    'date' => '2025-09-20T14:03:09.000000Z',
], $chapters[0] ?? null);
$c1941 = array_values(array_filter($chapters, fn($c) => $c['id'] === 'solo-leveling/chapter-194-1'))[0] ?? null;
check('chapter 194.1 number', ($c1941['number'] ?? null) === '194.1', $c1941);
check('chapter 194.1 number_float', ($c1941['number_float'] ?? null) === 194.1, $c1941);

// --- Search ---------------------------------------------------------------
check('search alias', mangaSearchAlias('Solo Leveling: Ragnarok!') === 'solo_leveling_ragnarok', mangaSearchAlias('Solo Leveling: Ragnarok!'));
$searchCards = mangaMapSearch(json_decode(file_get_contents($fixtures . 'search.json'), true));
check('search card 0', ($searchCards[0] ?? null) === [
    'id' => 'solo-leveling',
    'slug' => 'solo-leveling',
    'title' => 'Solo Leveling',
    'thumbnail' => 'https://img-r1.2xstorage.com/thumb/solo-leveling.webp',
    'status' => '',
    'latestChapter' => ['id' => 'solo-leveling/chapter-200', 'number' => '200', 'title' => 'Chapter 200'],
], $searchCards[0] ?? null);

// --- Cache: a failed refresh serves stale and leaves the file alone --------
$stalePayload = ['data' => [['slug' => 'stale-one']]];
$staleFile = MANGA_CACHE_DIR . '/popular/' . md5('page-1') . '.json';
@mkdir(dirname($staleFile), 0777, true);
file_put_contents($staleFile, json_encode($stalePayload));
$oldTime = time() - 7200;
touch($staleFile, $oldTime);
$before = file_get_contents($staleFile);
$fetcher = fn(string $url) => [429, ''];
$got = mangaCachedFetch('popular', 'page-1', 1800, function () use ($fetcher) {
    [$status, $body] = $fetcher('https://www.mangabats.com/genre/all?type=topview');
    if ($status !== 200) return null;
    $cards = mangaParseListing($body);
    return $cards ? ['data' => $cards] : null;
});
clearstatcache();
check('stale served on 429', $got === $stalePayload, $got);
check('stale file unchanged', file_get_contents($staleFile) === $before);
check('stale file mtime unchanged', filemtime($staleFile) === $oldTime, filemtime($staleFile));

// Fresh hit does not call the producer.
touch($staleFile);
$called = false;
$got = mangaCachedFetch('popular', 'page-1', 1800, function () use (&$called) { $called = true; return ['x' => 1]; });
check('fresh hit skips producer', !$called && $got === $stalePayload, $got);

// Miss with failure and no stale -> null, nothing written.
$got = mangaCachedFetch('popular', 'page-404', 1800, fn() => null);
check('miss + failure -> null', $got === null, $got);
check('miss + failure writes nothing', !file_exists(MANGA_CACHE_DIR . '/popular/' . md5('page-404') . '.json'));

// Miss with success -> written and returned.
$got = mangaCachedFetch('popular', 'page-2', 1800, fn() => ['data' => [1]]);
check('miss + success returns payload', $got === ['data' => [1]], $got);
check('miss + success writes file', file_exists(MANGA_CACHE_DIR . '/popular/' . md5('page-2') . '.json'));

// --- Adult filter ------------------------------------------------------------
function resetBlocklist(): void {
    foreach (glob(MANGA_CACHE_DIR . '/adult_*') ?: [] as $f) unlink($f);
}
resetBlocklist();

check('adult: Smut genre', mangaDetailIsAdult(['genres' => ['Romance', 'Smut']]) === true);
check('adult: Action only', mangaDetailIsAdult(['genres' => ['Action']]) === false);
check('adult: case-insensitive', mangaDetailIsAdult(['genres' => ['MATURE']]) === true);
check('adult: spaced genre', mangaDetailIsAdult(['genres' => ['Sexual Violence']]) === true);
check('adult: no genres', mangaDetailIsAdult([]) === false);

check('nothing blocked at start', mangaIsBlocked('winning-with-drawings') === false);
mangaBlock('winning-with-drawings');
check('blocked after mangaBlock', mangaIsBlocked('winning-with-drawings') === true);
$kept = mangaFilterCards($cards);
check('filter drops blocked card', count($kept) === 23, count($kept));
check('filter keeps others, reindexed', ($kept[0]['slug'] ?? null) === ($cards[1]['slug'] ?? 'x'), $kept[0]['slug'] ?? null);
$filtered = mangaFilterPayload(['data' => $cards, 'pagination' => ['current_page' => 1]]);
check('filterPayload filters data', count($filtered['data']) === 23);
$home = mangaFilterPayload(['trending' => $cards, 'recent' => $cards]);
check('filterPayload filters home lists', count($home['trending']) === 23 && count($home['recent']) === 23);
$onDisk = json_decode(file_get_contents(MANGA_CACHE_DIR . '/adult_slugs.json'), true);
check('blocklist file shape', ($onDisk['slugs']['winning-with-drawings'] ?? null) === 1 && isset($onDisk['cursor'], $onDisk['headDoneAt']), $onDisk);
check('no temp file left', !glob(MANGA_CACHE_DIR . '/adult_slugs.json.*'));
resetBlocklist();
mangaBlocklistUpdate(function (array &$d) {});
check('empty maps stay objects', strpos(file_get_contents(MANGA_CACHE_DIR . '/adult_slugs.json'), '"slugs":{}') !== false);
resetBlocklist();

// Crawl: head pages 1-2 of 8 genres = 16 requests, then backfill; budget respected.
$urls = [];
$sleeps = [];
$okFetch = function (string $url) use (&$urls, $newest) { $urls[] = $url; return [200, $newest]; };
$noSleep = function (int $s) use (&$sleeps) { $sleeps[] = $s; };
$made = mangaCrawlAdult(18, $okFetch, $noSleep);
check('crawl returns requests made', $made === 18 && count($urls) === 18, [$made, count($urls)]);
check('crawl head: adult p1 then p2', strpos($urls[0], '/genre/adult?type=newest&state=all&page=1') !== false
    && strpos($urls[1], 'page=2') !== false && strpos($urls[2], '/genre/smut?') !== false, array_slice($urls, 0, 3));
check('crawl sleeps 3s between requests only', count($sleeps) === 17 && array_unique($sleeps) === [3], $sleeps);
check('crawl blocks listed slugs', mangaIsBlocked('winning-with-drawings'));
$state = mangaBlocklistLoad();
check('head complete -> headDoneAt set', $state['headDoneAt'] > 0, $state['headDoneAt']);
check('backfill began at page 3 of adult', strpos($urls[16], '/genre/adult?type=newest&state=all&page=3') !== false, $urls[16]);
check('backfill cursor advanced', ($state['cursor']['adult'] ?? null) === 5, $state['cursor']);

// Next run: head is fresh, so it goes straight to the cursor.
$urls = [];
$made = mangaCrawlAdult(2, $okFetch, $noSleep);
check('second run skips head', $made === 2 && strpos($urls[0], 'page=5') !== false, $urls);

// 429 stops the run at once.
resetBlocklist();
$urls = [];
$limit = function (string $url) use (&$urls) { $urls[] = $url; return [429, '']; };
$made = mangaCrawlAdult(25, $limit, $noSleep);
check('429 stops after first request', $made === 1 && count($urls) === 1, [$made, count($urls)]);
check('429 leaves head unfinished', mangaBlocklistLoad()['headDoneAt'] === 0);

// 429 mid-run keeps what was learned.
resetBlocklist();
$n = 0;
$flaky = function (string $url) use (&$n, $newest) { return ++$n <= 2 ? [200, $newest] : [429, '']; };
$made = mangaCrawlAdult(25, $flaky, $noSleep);
check('429 mid-run stops, keeps blocks', $made === 3 && mangaIsBlocked('winning-with-drawings'), $made);

// Backfill finishes a genre when past the last page.
resetBlocklist();
$tail = function (string $url) { return [200, '<html></html>']; };
mangaBlocklistUpdate(function (array &$d) { $d['headDoneAt'] = time(); });
$made = mangaCrawlAdult(30, $tail, $noSleep);
$cur = mangaBlocklistLoad()['cursor'];
check('empty page ends each genre once', $made === 8 && count($cur) === 8 && array_unique(array_values($cur)) === [-1], [$made, $cur]);
resetBlocklist();

// --- Unknown slug -> not found, uncached ------------------------------------
$noTitle = fn(string $u) => [200, '<html><body><p>nothing</p></body></html>'];
$p = mangaDetailLookup('no-such-title', $notFound, $noTitle);
check('unknown slug: null + notFound', $p === null && $notFound === true, [$p, $notFound]);
check('unknown slug not cached', !file_exists(MANGA_CACHE_DIR . '/detail/' . md5('no-such-title') . '.json'));
$down = fn(string $u) => [503, ''];
$p = mangaDetailLookup('some-title', $notFound, $down);
check('upstream down: null, not notFound', $p === null && $notFound === false, [$p, $notFound]);
$gone = fn(string $u) => [404, ''];
mangaDetailLookup('gone-title', $notFound, $gone);
check('upstream 404 -> notFound', $notFound === true);

// --- Param + slug validation -------------------------------------------------
$_GET = ['q' => ['x'], 'page' => ['1'], 'slug' => ['a']];
check('array param -> empty string', mangaParam('q') === '' && mangaParam('missing') === '');
check('array page -> 1', mangaPageParam() === 1);
$_GET = ['q' => 'abc'];
check('string param passes', mangaParam('q') === 'abc');
check('slug regex rejects trailing newline', preg_match('/^[a-z0-9-]+\z/', "abc\n") === 0 && preg_match('/^[a-z0-9-]+\z/', 'abc') === 1);
$_GET = [];

// --- Cleanup ----------------------------------------------------------------
foreach (glob(MANGA_CACHE_DIR . '/adult_*') ?: [] as $f) unlink($f);
foreach (glob(MANGA_CACHE_DIR . '/*/*.json') ?: [] as $f) unlink($f);
foreach (glob(MANGA_CACHE_DIR . '/*') ?: [] as $d) rmdir($d);
@rmdir(MANGA_CACHE_DIR);

echo "$passes passed, $failures failed\n";
exit($failures === 0 ? 0 : 1);
