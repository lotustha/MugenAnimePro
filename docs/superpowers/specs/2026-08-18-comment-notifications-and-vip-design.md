# Comment notifications and VIP treatment — design

Date: 2026-08-18
Status: approved in outline, not implemented

## What this covers

Two features that share a surface (comments) and a data source (`proUntil`):

1. **Comment notifications** — four triggers: someone replied to my comment,
   someone liked my comment, a new comment on a title I favourited, and activity
   on an episode thread.
2. **VIP treatment in comments** — badge and priority placement, no flood
   cooldown and a longer character limit, coloured name and avatar ring, and
   reply notifications as a VIP feature.

## The constraint that shapes everything

`userTableHindi.favoriteHindiAnimeList` and `watchHindiAnimeHistory` are
**longtext JSON blobs**. There is no index of "who favourited X". Answering that
server-side means scanning every user row and parsing JSON on every comment
post — a full table scan per comment, growing with the user base.

So broadcast notifications must not query recipients at all. They use **FCM
topics**, exactly as episode notifications already do (`{title}_hindi`): the app
subscribes when you favourite a title, the server publishes, and FCM does the
fan-out for free.

That splits the four triggers into two mechanisms:

| Trigger | Channel | Why |
| --- | --- | --- |
| Reply to my comment | `user_<uid>` | One known recipient; server can check VIP before sending |
| Like on my comment | `user_<uid>` | Same |
| Comment on a favourited title | `comments_<slug>_hindi` | Unbounded recipients, not queryable |
| Episode thread activity | *folded into the title topic* | A topic per episode means thousands per device |

### Consequences of topic delivery

- **A topic send cannot exclude the person who caused it.** The payload carries
  `authorUid`; the client drops the notification when it matches its own uid.
  This is the standard approach and the only one available with topics.
- **A topic send cannot check the recipient's settings or VIP status.** Only the
  targeted (`user_<uid>`) sends can. Broadcast opt-outs are therefore enforced
  client-side, and by unsubscribing from the topic.

## Existing plumbing to reuse

- `corn.php` already holds `getAccessToken()` (OAuth from `service-account.json`)
  and `sendFcmNotification($accessToken, $anime, $topic)`, posting to
  `https://fcm.googleapis.com/v1/projects/noon-anime/messages:send` with a topic
  **condition**.
- **Extract those into `fcm.php`** so `index.php` can send too, and have
  `corn.php` include it. Do not copy them; two senders drift.
- Client `NotificationService` has `subscribeToTopic` / `unsubscribeFromTopic`
  and routes taps through `_routeFromData(data)`, dispatching on `data['type']`.

## Data model

### `commentsHindi` — no new columns

`uid` already identifies the recipient for reply and like notifications.

### New: `commentPushThrottleHindi`

```sql
CREATE TABLE IF NOT EXISTS `commentPushThrottleHindi` (
  `scope`      VARCHAR(191) NOT NULL,   -- 'title:/series/one-piece/' or 'like:<uid>'
  `lastSentAt` DATETIME     NOT NULL,
  PRIMARY KEY (`scope`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
```

Volume control is **not optional**. "New comment on a favourited title" is the
notification that gets an app uninstalled: One Piece could fire fifty times in
an evening. One push per title per hour, worded as a digest. Likes get the same
treatment per recipient.

### `userTableHindi` — no new columns

VIP is already derivable: `proUntil >= CURDATE()`.

## Notification triggers

Each fires from the action that causes it, inside `index.php`.

### 1. Reply to my comment — `user_<parentAuthorUid>`

In `postComment()`, after a successful insert with `parentId > 0`:

- Look up the parent's `uid`. **Skip if it equals the replier's uid** — nobody
  needs telling they replied to themselves.
- **VIP gate** (see "The reply-notification policy" below).
- Payload:
  ```json
  {
    "type": "comment_reply",
    "targetType": "anime|episode",
    "targetId": "/series/one-piece/",
    "detailUrl": "/series/one-piece/",
    "title": "One Piece",
    "imageUrl": "https://…",
    "commentId": "123",
    "authorUid": "<replier uid>"
  }
  ```
- Body: `"<replier display name> replied: <first 60 chars>"`.

### 2. Like on my comment — `user_<commentAuthorUid>`

In `reactToComment()`, only when the reaction was **added** (not removed), and
only when `uid != comment.uid`. Throttled at one per recipient per hour via
scope `like:<uid>`, worded as `"<n> people liked your comment"` when several
land inside the window.

### 3. New comment on a favourited title — `comments_<slug>_hindi`

In `postComment()`, for a top-level comment, after the insert.

- Topic name: `comments_` + the same sanitiser the app already uses for
  `{title}_hindi`, + `_hindi`. **The sanitiser must be shared, not
  reimplemented** — a topic name that differs by one character between publisher
  and subscriber delivers to nobody, silently.
- Throttled at one per title per hour, scope `title:<targetId>`.
- Payload as above with `"type": "comment_activity"` and `authorUid` for
  client-side self-suppression.

### 4. Episode thread activity — folded into trigger 3

An episode comment publishes to its **series** topic, with the episode number in
the body: `"Ep 296 · <n> new comments on Naruto"`. Resolving episode → series
reuses `commentTargetLink()`, already in `index.php` for the home feed.

A topic per episode would mean a device subscribing to thousands of topics; FCM
caps at 2000 per device and the subscription traffic alone would be absurd.

## Settings

`NotificationSettings` gains three booleans beside `newEpisodeAlerts` and
`animeRecommendations`:

```dart
bool commentReplies;      // default true
bool commentLikes;        // default true
bool commentsOnFavourites; // default false
```

`commentsOnFavourites` defaults **off**. It is the highest-volume and least
personal of the three, and an app that starts pushing other people's chatter
without being asked gets its notifications disabled wholesale — taking the
episode alerts, which people actually want, down with it.

Enforcement:

- Targeted (reply, like): checked **server-side** before sending, so a disabled
  notification costs nothing.
- Broadcast (favourites): enforced by **subscribing/unsubscribing the topic**
  when the setting or the favourite changes, with a client-side drop as a
  backstop for stale subscriptions.

## Client

### Subscription lifecycle

- On sign-in: `subscribeToTopic('user_<uid>')`.
- On sign-out: `unsubscribeFromTopic('user_<uid>')` **before** clearing the uid.
  Otherwise the next person to use the device receives the previous user's reply
  notifications — the one genuinely serious failure mode in this design.
- On favouriting a title, when `commentsOnFavourites` is on: subscribe
  `comments_<slug>_hindi`; unsubscribe on unfavouriting or on turning the setting
  off. Turning the setting on subscribes for the whole existing list.

### Tap routing

`_routeFromData` gains two branches:

- `comment_reply` → open the target's thread directly (detail page for an anime
  target, player for an episode target, matching the home feed's behaviour) with
  the comments sheet already open. Landing on the page without the sheet makes
  the notification feel like it lost the thing it promised.
- `comment_activity` → same, without the sheet.

### Self-suppression

Foreground and background handlers drop any message whose `authorUid` equals the
signed-in uid, before it reaches the tray.

## VIP treatment

### Server

- `commentRow()` gains `"isVip" => (bool)` from a join:
  `LEFT JOIN userTableHindi u ON u.uid = c.uid` and
  `u.proUntil >= CURDATE() AS isVip`.
- `listComments()` orders `isVip DESC` **before** the requested sort, so VIP sits
  on top within each page. The ordering stays stable across pages, so
  LIMIT/OFFSET pagination is unaffected.
- `postComment()`: skip the 30-second cooldown when the poster is VIP, and raise
  `commentMaxLength()` from 500 to 1000 for them. Both checked server-side;
  the client mirrors the limit only so the composer stops someone mid-sentence.

### Client

- `AnimeComment` gains `isVip`.
- Gold badge beside the name, name rendered in the accent colour, avatar ring.
- Composer `maxLength` follows the viewer's own VIP status.

### The reply-notification policy

**As chosen: reply notifications are VIP-only.** A free user whose comment is
replied to receives nothing.

**Recommended alternative, not implemented:** everyone receives reply
notifications; VIPs receive them instantly, free users get theirs batched hourly.

The reason for the recommendation, on record: a free user who is replied to and
never told will not come back to answer, so the thread dies — and threads dying
costs the VIPs the conversation they paid to be prominent in. This got sharper
with the home comments feed, whose entire job is pulling people into threads it
would then leave them unable to follow.

The difference is one branch in the reply-notification gate. Flipping it later
costs nothing; it is called out here so the choice stays visible rather than
becoming an accident.

## Failure modes worth designing for

| Failure | Handling |
| --- | --- |
| Topic name mismatch between publisher and subscriber | Share one sanitiser; unit-test it against real titles with punctuation and non-ASCII |
| Sign-out leaves `user_<uid>` subscribed | Unsubscribe before clearing the uid; verify on a shared device |
| FCM send fails | Log and continue — a comment must still post when the push fails |
| Notification for a deleted or hidden comment | Tap resolves the target, not the comment; a missing comment lands on the thread |
| Throttle table grows forever | Rows are one per title and one per user; prune anything older than 30 days in `corn.php` |
| A reported comment triggering a push | Send before any report can exist; report-hiding removes it from the thread, not the tray |

## Testing

- **Dart unit**: topic-name sanitiser (shared with episode alerts), payload →
  route resolution for both new types, self-suppression by `authorUid`,
  settings gating.
- **PHP, exercised over HTTP against a throwaway target** as the comment work in
  this session was: reply notification skipped for self-reply; like notification
  skipped on un-react; throttle window honoured; VIP cooldown bypass; VIP length
  limit; `isVip` sort order.
- **Manual on device**: two accounts, one VIP, one not — the case the automated
  tests cannot cover, and the one where a wrong topic silently delivers nothing.

## Suggested build order

1. `fcm.php` extracted from `corn.php`, with `corn.php` switched to it and
   verified still sending. Nothing else works without this and it is the only
   step that can break an existing feature.
2. `isVip` end to end — server field, sort, cooldown and length exemptions,
   client badge. Self-contained, visible, and no notification risk.
3. `user_<uid>` subscription lifecycle, including the sign-out case.
4. Reply notifications, then likes with throttling.
5. Favourite-topic subscription and the broadcast trigger, defaulted off.
6. Settings toggles.

Steps 1–2 are worth shipping alone: VIP treatment is the half with no delivery
risk, and it makes the tier visible immediately.

## Open decision

Only one: the reply-notification policy above. Everything else is settled.
