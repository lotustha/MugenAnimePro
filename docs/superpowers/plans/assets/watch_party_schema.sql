-- Watch Party backend schema (Task 4, 2026-08-31).
-- Deployed to production DB `sql_anime_mugenstream_fun` via `mysql` over SSH.
-- Mirrors the style of the existing commentsHindi/trendingEventsHindi tables
-- in index.php: InnoDB, ROW_FORMAT=DYNAMIC, utf8mb4. Additive only — these are
-- brand-new tables, nothing existing was touched.
--
-- Source of truth for the column list is spec §2.1
-- (docs/superpowers/specs/2026-08-31-watch-party-design.md). Extra secondary
-- indexes below (host_status, party_lastSeen) are additions on top of the
-- spec's minimum, added for the query patterns party.php actually runs
-- (one-live-party-per-host check, 3-per-day cap, presence counts).

CREATE TABLE IF NOT EXISTS `watchParties` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `hostUid` VARCHAR(64) NOT NULL,
  `title` VARCHAR(80) NOT NULL,
  `animeTitle` VARCHAR(255) NOT NULL,
  `detailUrl` VARCHAR(500) NOT NULL,      -- normalized relative, per the detailUrl trap
  `episodePath` VARCHAR(500) NOT NULL,
  `posterUrl` VARCHAR(500) NOT NULL,      -- denormalized for the home card
  `visibility` ENUM('public','private') NOT NULL DEFAULT 'public',
  `inviteCode` CHAR(6) NULL,              -- private only; UNIQUE; A-Z0-9 minus 0/O/1/I
  `status` ENUM('live','ended') NOT NULL DEFAULT 'live',
  `memberCap` SMALLINT NOT NULL,          -- 25 free host, 100 VIP host
  `createdAt` DATETIME NOT NULL,
  `lastActiveAt` DATETIME NOT NULL,
  `lastNudgeAt` DATETIME(3) NULL,         -- FCM nudge coalescing (Task 5+)
  `endedAt` DATETIME NULL,
  PRIMARY KEY (`id`),
  UNIQUE KEY `inviteCode` (`inviteCode`),
  KEY `status_visibility_active` (`status`,`visibility`,`lastActiveAt`),
  KEY `host_status` (`hostUid`,`status`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `watchPartyMembers` (
  `partyId` INT UNSIGNED NOT NULL,
  `uid` VARCHAR(64) NOT NULL,
  `displayName` VARCHAR(100) NOT NULL,    -- denormalized at join, like comments
  `photoUrl` VARCHAR(500) NULL,
  `isVip` TINYINT(1) NOT NULL DEFAULT 0,  -- server-derived (proUntil >= CURDATE())
  `joinedAt` DATETIME NOT NULL,
  `lastSeenAt` DATETIME NOT NULL,         -- heartbeat; presence = within 30s
  `playheadSeconds` INT NULL,
  PRIMARY KEY (`partyId`,`uid`),
  KEY `party_lastSeen` (`partyId`,`lastSeenAt`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `watchPartyMessages` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `partyId` INT UNSIGNED NOT NULL,
  `uid` VARCHAR(64) NOT NULL,
  `displayName` VARCHAR(100) NOT NULL,
  `photoUrl` VARCHAR(500) NULL,
  `isVip` TINYINT(1) NOT NULL DEFAULT 0,
  `kind` ENUM('user','system') NOT NULL DEFAULT 'user',  -- system = "X joined/left/was kicked"
  `body` VARCHAR(500) NOT NULL,
  `createdAt` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `partyId_id` (`partyId`,`id`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS `watchPartyBans` (
  `partyId` INT UNSIGNED NOT NULL,
  `uid` VARCHAR(64) NOT NULL,
  `bannedAt` DATETIME NOT NULL,
  PRIMARY KEY (`partyId`,`uid`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4;

-- Task 5 addition (2026-08-31). The `report` action's fallback table per the
-- task brief: no existing moderation table could be safely reused —
-- `commentReportsHindi` (index.php) is keyed on `commentId`, a wholly
-- different id space from `watchPartyMessages.id`, so pointing party reports
-- at it would silently misattribute reports the moment the two id spaces
-- happened to collide on a value. Additive, brand-new table.
CREATE TABLE IF NOT EXISTS `watchPartyReports` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
  `partyId` INT UNSIGNED NOT NULL,
  `messageId` INT UNSIGNED NULL,
  `reportedUid` VARCHAR(64) NOT NULL,
  `reporterUid` VARCHAR(64) NOT NULL,
  `createdAt` DATETIME NOT NULL,
  PRIMARY KEY (`id`),
  KEY `partyId` (`partyId`),
  KEY `reportedUid` (`reportedUid`)
) ENGINE=InnoDB ROW_FORMAT=DYNAMIC DEFAULT CHARSET=utf8mb4;

-- 2026-09-01 host sync (additive)
ALTER TABLE `watchParties`
  ADD COLUMN `hostPlayheadSeconds` INT NULL,
  ADD COLUMN `hostPaused` TINYINT NOT NULL DEFAULT 0,
  ADD COLUMN `hostStateAt` DATETIME NULL;
