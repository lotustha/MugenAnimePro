# Backend changes — hindianime.mugenstream.fun (2026-07-28)

Server: `185.194.218.69` (aaPanel / nginx / MySQL). Web root:
`/www/wwwroot/hindianime.mugenstream.fun`. DB: `sql_anime_mugenstream_fun`
(config in `configuration.php`), tables `userTableHindi` + `unlockedEpisodes`.

These files are deployed on the server, not built into the Flutter app. This
folder holds reference copies for version history. `index.php` was edited in
place (aaPanel keeps timestamped `.bak-*` backups; a `index.php.bak-claude-*`
backup was also made before editing).

## 1. Schema fix (root cause of "database not working")

Every `POST /user` was throwing `Field 'favoriteMangaList' doesn't have a
default value` (MySQL strict mode) because `upsertUser()` inserted only 7 of the
NOT-NULL/no-default columns → **0 rows ever saved**. Applied once:

```sql
ALTER TABLE userTableHindi MODIFY favoriteMangaList LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY favoriteHindiAnimeList LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY watchMangaHistory LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY watchHindiAnimeHistory LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY notificationSubscriptionList LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY notificationHindiSubscriptionList LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY appSettings LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY favoriteAnimeList LONGTEXT NULL;
ALTER TABLE userTableHindi MODIFY watchAnimeHistory LONGTEXT NULL;
ALTER TABLE userTableHindi ADD COLUMN proUntil DATE NULL DEFAULT NULL;  -- pro/ad-free
```

## 2. `index.php` — `upsertUser()`

- Now also persists `notificationSubscriptionList`.
- Wrapped `execute()` in `try/catch (mysqli_sql_exception)` → returns a JSON
  error instead of an uncaught HTML 500.

## 3. `index.php` — `getUserDetails()`

- Returns an explicitly-typed payload:
  - `showAds` (int) **derived from `proUntil`**: `0` while `proUntil >= today`,
    else the stored value (default `1`). Ads auto-resume after the date — no cron.
  - `coins` cast to int.
  - list fields (`favoriteAnimeList`, `watchAnimeHistory`,
    `notificationSubscriptionList`, …) return `"[]"` instead of SQL `NULL`, and
    `appSettings` returns `"{}"`, so the app never `jsonDecode(null)`.

## 4. `settings.php` (new) — Pro / ad-free admin panel

- Password-gated (`admin_config.php`, server-only). Session + CSRF, noindex,
  no-cache, prepared statements.
- Look up an account by email (or exact uid), set "ad-free until <date>"
  (`proUntil`), or remove pro. Shows a recent-accounts list.
- Effect flows automatically: `getUserDetails` returns `showAds=0` while ad-free,
  the app maps that to `globalShowAds=false`, and `RewardPageController`
  already treats `globalShowAds == false` as premium.

## 5. Notification cron (`corn.php`)

- **No change.** Already scheduled: `*/10 * * * * curl … /corn.php`. FCM pipeline
  verified working (validate-only send → HTTP 200). It fires on the next
  genuinely-new episode drop; the app-side default (all_hindi ON) is what
  restores delivery to users.

## Verified on the live server
- `POST /user` → `{"status":"success"}` (was a fatal 500).
- `GET /user` → typed payload, lists non-null, `notificationSubscriptionList`
  persisted.
- `proUntil` in the future → `showAds=0`.
- `settings.php`: unauth → login; login → panel; search → no crash.

---

# Backend changes — VIP subscriptions v2 + RTDN (2026-08-18)

Deployed live and verified. Backups: `index.php.bak-claude-rtdn-202608180011`,
`admin_config.php.bak-claude-*`.

## 6. `purchases.subscriptions.get` → `purchases.subscriptionsv2.get`

The legacy endpoint is deprecated, predates base plans/offers, and takes the
productId **in the URL** — which forced the server to trust the client's claim
about what it bought. v2 takes only the purchase token and reports the product
itself, so `verifyVipPurchase` now records Play's productId, not the app's.

Response fields changed with it:

| v1 | v2 |
|---|---|
| `expiryTimeMillis` | `lineItems[].expiryTime` (RFC3339) |
| `paymentState` 1/2 | `subscriptionState` enum |

Entitlement is granted for `ACTIVE`, `IN_GRACE_PERIOD` and `CANCELED` — a
cancelled subscription has still paid for the period it is in — and refused for
`PENDING`, `ON_HOLD`, `PAUSED`, `EXPIRED`.

`proUntil` is still a DATE from `date('Y-m-d', $expiry)`. Note PHP here runs in
`PRC` (+08:00) while the OS is +0545; `date()` (not `gmdate()`) is correct
because `getUserDetails` compares against `date('Y-m-d')` in that same zone, and
rounding up to the end of the local day can only ever be generous to a payer.

## 7. RTDN webhook — `POST /play/rtdn?key=<RTDN_SHARED_SECRET>`

Why it exists: `proUntil` is Play's expiry, and that date only moves when
someone re-reads it. Android hands a *renewal* to the app **only** through
`restorePurchases()`, so without this a monthly subscriber went ad-free for 30
days and then started seeing ads while Play kept charging them.

- The notification's contents are **not trusted**. The purchase token is used
  purely as a trigger to re-read the subscription from Play, which stays the only
  source of truth — so a forged notification costs one wasted API call.
- `linkedPurchaseToken` is followed, so upgrade/downgrade/re-subscribe (Play
  issues a NEW token and links the old) still maps to the right uid.
- `notificationType` 12 (REVOKED = refund/chargeback) clears `proUntil`. It is
  the only path that must *shorten* an entitlement, so it deliberately bypasses
  `grantVip`'s `GREATEST()` guard.
- Always answers 200 once the secret checks out — including unknown tokens and
  Pub/Sub's test message. Any other status makes Google redeliver for days.
- Secret lives in `admin_config.php` (server-only), same as the admin password.

Shared helpers so the app path and the webhook cannot drift: `vipPackageName()`,
`vipProductIds()`, `playAccessToken()`, `playSubscriptionV2()`,
`entitlementFromV2()`, `ensureVipPurchaseTable()`, `uidForPurchaseToken()`,
`grantVip()`.

**`vipPackageName()` is a function, not a `const` — do not "tidy" it.** PHP
hoists function declarations but executes top-level `const` in source order, and
the router calls `verifyVipPurchase()` near line 173, long before a constant
declared at line ~970 exists. That exact mistake took purchase verification down
with "Uncaught Error: Undefined constant VIP_PACKAGE" during this deploy; caught
by smoke test and rolled back within a minute.

## 8. nginx — stop serving log files

`open_basedir` confines PHP to the site dir and `/tmp`, so `/www/wwwlogs` is
unwritable from PHP (it raises a warning that prints into the webhook's JSON
response). `rtdn.log` therefore lives in the web root, and a new additive vhost
extension refuses to serve it:

`/www/server/panel/vhost/nginx/extension/hindianime.mugenstream.fun/deny-logs.conf`

It also closes a pre-existing hole: `error_log` (43 MB), `debug.txt`,
`debug.php`, `debug.txr` and `debug_response.json` were all downloadable and now
return 404.

## Google Cloud / Play Console wiring

Topic `projects/noon-anime/topics/play-rtdn`, subscription
`projects/noon-anime/subscriptions/play-rtdn-sub`. The subscription must be
**push**, delivering to:

`https://hindianime.mugenstream.fun/play/rtdn?key=<RTDN_SHARED_SECRET>`

The topic also needs **Pub/Sub Publisher** granted to
`google-play-developer-notifications@system.gserviceaccount.com`, or Play
silently never publishes.

## Verified on the live server (2026-08-18)

- `php -l` clean; staged-then-swapped, never edited in place.
- `entitlementFromV2` unit-tested against 13 fixtures (all states, unknown
  product, missing expiry, empty body) — all pass.
- Real Play API pre-flight: OAuth token OK; `subscriptionsv2` with a bogus token
  returns 400 "Invalid Value", not 401/403, proving URL + SA authorization.
- Webhook: no key → 403; wrong key → 403; `?key[]=` array → 403 (not a PHP 8
  TypeError); test message → 200 ignored; wrong package → 200 ignored; unknown
  token → 200 ignored; non-JSON body → 200 ignored.
- **End-to-end with a real purchase token**: synthetic RENEWED → re-verified
  against Play → `{"status":"success","proUntil":"2026-09-17"}`, logged, and the
  subscriber's date correctly left unchanged (already Play's truth).
- Unchanged endpoints re-checked: `GET /user`, `POST /user`, content API, and
  `settings.php` all still 200.

## 9. mbstring installed (2026-08-18)

aaPanel compiled PHP 8.3.30 **without** `--enable-mbstring`, so `mb_strlen()`
and `mb_substr()` were fatal errors on this box — and `php -l` cannot catch
that, because an undefined function is a runtime error. It surfaced when the
comment endpoints went live and every over-length check 500'd.

No PHP source tree was on disk, so the extension was built from source against
this exact install:

```bash
curl -O https://www.php.net/distributions/php-8.3.30.tar.gz
cd php-8.3.30/ext/mbstring
/www/server/php/83/bin/phpize                       # php83's own, not the system one
./configure --with-php-config=/www/server/php/83/bin/php-config --enable-mbstring
make -j$(nproc)
cp modules/mbstring.so /www/server/php/83/lib/php/extensions/no-debug-non-zts-20230831/
```

Then `extension = mbstring.so` was added after the existing `extension = zip.so`
line in **both** `/www/server/php/83/etc/php.ini` (FPM) and `php-cli.ini` (CLI) —
they are separate files here and CLI does not read php.ini.

Oniguruma was already installed, so this is a full build: `mb_ereg` works too.

**Order matters, because three sites share this PHP-FPM** (hindianime,
anime.mugenstream.fun, mail.balapasa.com.np) and a bad `.so` takes all of them
down on reload:

1. Build it.
2. Test in a throwaway CLI process — `php -d extension=mbstring.so -r '...'` —
   while php.ini is still untouched.
3. Back up both ini files.
4. `php-fpm -t` before reloading.
5. Graceful **reload**, not restart.
6. Verify over HTTP (`php_sapi_name()` must say `fpm-fcgi`, not `cli`).

Verified after reload: 450 Devanagari characters measure 450, not 1350 bytes;
FPM reports 26 healthy workers.

Backups: `php.ini.bak-claude-202608181508`, `php-cli.ini.bak-claude-202608181508`.

**The PCRE-based `commentStrLen()`/`commentSubstr()` helpers stay.** They are
correct and tested, and depending on PCRE alone means the comment endpoints keep
working if the extension is lost in a future PHP rebuild or a move to another
host. Rewriting them to `mb_*` would be churn with no user-visible gain.

Unrelated notes discovered while verifying, both pre-existing:
`anime.mugenstream.fun/` 404s from its own `index.php` router (it is an API, not
a page), and `mail.balapasa.com.np` has no `ssl_certificate` in its vhost, so it
serves over http only.

## 10. Comment threads: replies, reactions, sorting (2026-08-18)

`commentsHindi` gained `parentId` (NULL = top level) and a denormalised
`reactionCount`, plus a new `commentReactionsHindi(commentId, uid)`.

**The schema change is a real migration** — `migrateCommentTables()`, called by
every comment endpoint — not a `CREATE TABLE IF NOT EXISTS`. That table already
existed in production, so the CREATE would have succeeded while silently
skipping the new columns, and every reply query would then have failed at
runtime with `php -l` still clean.

| Endpoint | Notes |
|---|---|
| `GET /comments?sort=latest\|top\|oldest` | top-level only; returns `replyCount`, `reactionCount`, `myReaction` |
| `GET /comments/replies?commentId=&uid=` | one thread, oldest first |
| `POST /comments/react {uid,commentId}` | toggles; returns resulting state |
| `GET /comments/summary?targetType=&targetId=&uid=` | count + newest comment + its newest reply, for the detail-page card |

Design points that are load-bearing:

- **Replies are one level deep, enforced server-side.** A reply must hang off a
  visible, top-level comment on the *same target*. Without those three checks a
  client could reply to a reply, resurrect a hidden comment into a thread, or
  attach a reply to a different title.
- **`reactionCount` is recounted from `commentReactionsHindi` on every toggle**,
  never incremented, so the denormalised column cannot drift from the rows.
- **`ORDER BY` is whitelisted** in `commentOrderBy()`. The sort arrives from the
  client and an ORDER BY is one of the few places a prepared statement cannot
  bind for us.
- **Deleting a comment deletes its replies.** Orphans would be invisible to every
  thread query while still inflating the summary count.
- The summary's `replyCount` uses the same correlated subquery as the list. It
  originally selected `c.*` alone and reported 0 while `latestReply` held a real
  reply — a field that quietly disagreed with the object beside it.

## 11. `GET /user/stats?uid=` (2026-08-18)

Returns `{ratings, comments}` for the profile page. Counted server-side because
those rows exist only in the database — the device knows its own favourites and
history but has never been told how much an account has rated or said. Both
counts probe `SHOW TABLES` first, so a fresh install that hits this before
either table exists gets zero rather than a 500.

Profile pictures are deliberately **not** uploads: the app uses the Google photo
when present, otherwise a generated tile (initial over one of eight gradients),
stored in Firebase `photoURL` as `avatar:N`. An uploaded image shown beside every
comment would be user-generated content in the Play sense — the same obligations
as the comments themselves, but far harder to review — plus storage cost. That
decision is why no image endpoint exists here.
