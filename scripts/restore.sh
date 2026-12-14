#!/bin/sh
# TASK B2 — restore a backup.  Run with:  make restore FILE=backups/backup_XXXX.sql.gz
#
# Steps:
#  1. check that FILE was given and exists, and that FILE.sha256 exists
#  2. REFUSE a file that is not intact: compute the SHA-256 of FILE itself and compare
#     it with the first field of FILE.sha256; also check gzip -t. Exit with an error
#     BEFORE touching the database if anything is wrong.
#  3. load the dump:   gunzip -c FILE | docker compose exec -T db sh -c 'psql ... -v ON_ERROR_STOP=1 --single-transaction'
#     --single-transaction: if one statement fails, nothing is changed (all or nothing)
set -eu
FILE="${1:-}"
CHECKSUM_FILE="${FILE}.sha256"


sum256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
  echo "usage: sh scripts/restore.sh <backup_file.sql.gz>" >&2
  echo "error: backup file not found: $FILE" >&2
  exit 1
fi

if [ ! -f "$CHECKSUM_FILE" ]; then
  echo "error: checksum file not found: $CHECKSUM_FILE" >&2
  exit 1
fi

EXPECTED="$(cut -d' ' -f1 "$CHECKSUM_FILE" | head -n 1)"
ACTUAL="$(sum256 "$FILE")"
if [ -z "$EXPECTED" ] || [ "$EXPECTED" != "$ACTUAL" ]; then
  echo "error: checksum mismatch for $FILE (expected $EXPECTED, got $ACTUAL)" >&2
  exit 1
fi

if ! gzip -t "$FILE" 2>/dev/null; then
  echo "error: backup archive failed gzip integrity check: $FILE" >&2
  exit 1
fi

gunzip -c "$FILE" | docker compose exec -T db sh -c \
  'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 --single-transaction' >/dev/null

echo "restore completed: $FILE"
