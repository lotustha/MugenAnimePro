#!/bin/bash
# Nightly dump of the hindianime database.
#
# Added after a routing mistake deleted a live account row and it emerged that
# this database -- 113k+ accounts -- had no backup of any kind. The only dumps
# on this box were for other projects.
#
# Credentials live in /root/.hindianime-backup.cnf (0600) rather than on the
# command line: anything passed as -pPASSWORD is visible to every user via ps.
set -euo pipefail

DB=sql_anime_mugenstream_fun
CNF=/root/.hindianime-backup.cnf
DIR=/root/backups

mkdir -p "$DIR"
OUT="$DIR/hindianime-$(date +%F).sql.gz"

# --single-transaction so the dump is consistent without locking the tables the
# live app is reading from.
mysqldump --defaults-file="$CNF" --single-transaction --quick "$DB" | gzip > "$OUT"

# Fail loudly on an empty or truncated dump rather than leaving a useless file
# that looks like a backup until the day it is needed.
if ! gzip -t "$OUT" 2>/dev/null; then
  echo "$(date -Is) FAILED: $OUT is not valid gzip" >&2
  exit 1
fi
if [ "$(stat -c%s "$OUT")" -lt 100000 ]; then
  echo "$(date -Is) FAILED: $OUT is suspiciously small" >&2
  exit 1
fi

find "$DIR" -name 'hindianime-*.sql.gz' -mtime +14 -delete
echo "$(date -Is) wrote $OUT ($(stat -c%s "$OUT") bytes)"
