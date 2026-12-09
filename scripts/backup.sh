#!/bin/sh
# TASK B1 — take a backup of the database.  Run with:  make backup
#
# Steps, in this order:
#  1. create the backup folder (BACKUP_DIR, default "backups") with permission 700
#  Tip: put `umask 077` near the top, then every file the script creates is owner-only.
#  2. dump the database:   docker compose exec -T db sh -c 'pg_dump ...' | gzip > <file>
#     file name: backup_YYYYmmdd_HHMMSS.sql.gz
#     use --clean --if-exists --no-owner --no-privileges so a restore replaces the tables
#     and also works on another machine
#  3. make sure the file is a valid, non-empty dump (gzip -t, and it contains "CREATE TABLE");
#     a failed pg_dump still leaves a tiny valid .gz, so a bare exit code is not enough
#     (tip: dump to <file>.part first and rename it only after the check passes)
#  4. write the SHA-256 checksum next to it: <file>.sha256  in the format "<hex>  <file name>"
#     (sha256sum on Linux, shasum -a 256 on macOS)
#  5. set permission 600 on the backup and on the checksum file
#  6. keep only the newest N backups, N = `go run ./cmd/policy retention_count`
# Check your work with: make check-backup
set -eu
BACKUP_DIR="${BACKUP_DIR:-backups}"

sum256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

TS="$(date +%Y%m%d_%H%M%S)"
BASENAME="backup_${TS}.sql.gz"
TARGET="${BACKUP_DIR}/${BASENAME}"
if [ -e "$TARGET" ]; then
  sleep 1
  TS="$(date +%Y%m%d_%H%M%S)"
  BASENAME="backup_${TS}.sql.gz"
  TARGET="${BACKUP_DIR}/${BASENAME}"
fi

TMP="${TARGET}.part"
trap 'rm -f "$TMP"' EXIT

docker compose exec -T db sh -c \
  'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists --no-owner --no-privileges' \
  | gzip > "$TMP"

if [ ! -s "$TMP" ] || ! gzip -t "$TMP" || ! gunzip -c "$TMP" | grep -q "CREATE TABLE"; then
  echo "backup failed: dump is empty, invalid gzip, or missing CREATE TABLE" >&2
  exit 1
fi

mv "$TMP" "$TARGET"
trap - EXIT

HASH="$(sum256 "$TARGET")"
printf '%s  %s\n' "$HASH" "$BASENAME" > "${TARGET}.sha256"
chmod 600 "$TARGET" "${TARGET}.sha256"

KEEP="$(go run ./cmd/policy retention_count)"
i=0
ls -1t "$BACKUP_DIR"/backup_*.sql.gz 2>/dev/null | while IFS= read -r f; do
  i=$((i + 1))
  if [ "$i" -gt "$KEEP" ]; then
    rm -f "$f" "${f}.sha256"
  fi
done

echo "backup created: $TARGET"