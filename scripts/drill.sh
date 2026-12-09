#!/bin/sh
# TASK B3 — disaster drill.  Run with:  make drill
#
# It proves that your backup works and measures your real RTO. Steps:
#  1. RPO check: find the newest backup in BACKUP_DIR; compare its age with
#     `go run ./cmd/policy rpo_hours`
#  2. take a fresh backup (sh scripts/backup.sh); count the rows of participants and users
#  3. the disaster: wipe the WHOLE database content, not just one table:
#       DROP SCHEMA public CASCADE; CREATE SCHEMA public;
#  4. note the start time, restore the newest backup (sh scripts/restore.sh <file>), note the end time
#  5. count the rows again: they must be equal to step 2
#  6. compare the elapsed seconds with `go run ./cmd/policy rto_minutes`
#  7. make a corrupted copy of the backup (for example cut it in half and copy the
#     checksum file next to it) and check that scripts/restore.sh REFUSES it; delete the copy
#  Print PASS or FAIL for each step and exit with an error if any step failed.
#  Print a short summary at the end (rows before/after, seconds vs RTO, backup age vs RPO):
#  this output goes on slide 9 and into the report appendix.
#  Helper for SQL from the shell (the same one check-backup.sh uses):
#    sql() { docker compose exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -t -A -c "$1"' sh "$1"; }
#    sql 'SELECT COUNT(*) FROM participants'
#  File age in seconds: $(date +%s) minus  stat -c %Y FILE  (Linux)  or  stat -f %m FILE  (macOS)
# Check your work with: make check-backup
set -eu

umask 077

BACKUP_DIR="${BACKUP_DIR:-backups}"
FAILS=0

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }
sql() { docker compose exec -T db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -t -A -c "$1"' sh "$1"; }
mtime() { stat -c '%Y' "$1" 2>/dev/null || stat -f '%m' "$1" 2>/dev/null; }

RPO_HOURS="$(go run ./cmd/policy rpo_hours)"
RTO_MINUTES="$(go run ./cmd/policy rto_minutes)"
RPO_SECONDS=$((RPO_HOURS * 3600))
RTO_SECONDS=$((RTO_MINUTES * 60))

# Step 1: RPO check on existing newest backup
EXISTING="$(ls -1t "$BACKUP_DIR"/backup_*.sql.gz 2>/dev/null | head -n 1 || true)"
AGE_TEXT="none"
if [ -n "$EXISTING" ] && [ -f "$EXISTING" ]; then
  NOW="$(date +%s)"
  FILE_MTIME="$(mtime "$EXISTING")"
  AGE_SEC=$((NOW - FILE_MTIME))
  AGE_TEXT="${AGE_SEC}s"
  if [ "$AGE_SEC" -le "$RPO_SECONDS" ]; then
    pass "Step 1 (RPO check): newest backup age ${AGE_SEC}s <= RPO ${RPO_SECONDS}s (${RPO_HOURS}h)"
  else
    fail "Step 1 (RPO check): newest backup age ${AGE_SEC}s > RPO ${RPO_SECONDS}s (${RPO_HOURS}h)"
  fi
else
  fail "Step 1 (RPO check): no existing backup found in $BACKUP_DIR"
fi

# Step 2: Take a fresh backup and count rows
if sh scripts/backup.sh; then
  pass "Step 2 (fresh backup): scripts/backup.sh succeeded"
else
  fail "Step 2 (fresh backup): scripts/backup.sh failed"
  exit 1
fi

NEWEST="$(ls -1t "$BACKUP_DIR"/backup_*.sql.gz 2>/dev/null | head -n 1 || true)"
if [ -z "$NEWEST" ] || [ ! -f "$NEWEST" ]; then
  fail "Step 2 (fresh backup): could not locate newest backup file"
  exit 1
fi

P_BEFORE="$(sql 'SELECT COUNT(*) FROM participants')"
U_BEFORE="$(sql 'SELECT COUNT(*) FROM users')"
pass "Step 2 (row count before): participants=${P_BEFORE}, users=${U_BEFORE}"

# Step 3: Simulate disaster by wiping public schema
if sql 'DROP SCHEMA public CASCADE; CREATE SCHEMA public;' >/dev/null; then
  pass "Step 3 (disaster simulation): dropped and recreated public schema"
else
  fail "Step 3 (disaster simulation): failed to wipe schema"
  exit 1
fi

# Step 4: Restore newest backup and measure elapsed time
START_TS="$(date +%s)"
if sh scripts/restore.sh "$NEWEST"; then
  END_TS="$(date +%s)"
  ELAPSED=$((END_TS - START_TS))
  pass "Step 4 (restore): restored $NEWEST in ${ELAPSED}s"
else
  END_TS="$(date +%s)"
  ELAPSED=$((END_TS - START_TS))
  fail "Step 4 (restore): scripts/restore.sh failed after ${ELAPSED}s"
fi

# Step 5: Verify row counts match
P_AFTER="$(sql 'SELECT COUNT(*) FROM participants' 2>/dev/null || echo 'error')"
U_AFTER="$(sql 'SELECT COUNT(*) FROM users' 2>/dev/null || echo 'error')"
if [ "$P_BEFORE" = "$P_AFTER" ] && [ "$U_BEFORE" = "$U_AFTER" ]; then
  pass "Step 5 (data verification): participants=${P_AFTER}, users=${U_AFTER} match before counts"
else
  fail "Step 5 (data verification): before (${P_BEFORE}/${U_BEFORE}) != after (${P_AFTER}/${U_AFTER})"
fi

# Step 6: Compare restore time with RTO
if [ "$ELAPSED" -le "$RTO_SECONDS" ]; then
  pass "Step 6 (RTO check): restore took ${ELAPSED}s <= RTO ${RTO_SECONDS}s (${RTO_MINUTES}m)"
else
  fail "Step 6 (RTO check): restore took ${ELAPSED}s > RTO ${RTO_SECONDS}s (${RTO_MINUTES}m)"
fi

# Step 7: Corrupted backup refusal check
CORRUPT="${BACKUP_DIR}/drill_corrupt_copy.sql.gz"
SIZE="$(wc -c < "$NEWEST" | tr -d ' ')"
HALF=$((SIZE / 2))
head -c "$HALF" "$NEWEST" > "$CORRUPT"
cp "${NEWEST}.sha256" "${CORRUPT}.sha256"
chmod 600 "$CORRUPT" "${CORRUPT}.sha256"

if sh scripts/restore.sh "$CORRUPT" >/dev/null 2>&1; then
  fail "Step 7 (corrupt backup test): restore.sh unexpectedly accepted corrupted backup"
else
  pass "Step 7 (corrupt backup test): restore.sh refused corrupted backup"
fi
rm -f "$CORRUPT" "${CORRUPT}.sha256"

echo
echo "=== Disaster Drill Summary ==="
echo "Rows before : participants=${P_BEFORE}, users=${U_BEFORE}"
echo "Rows after  : participants=${P_AFTER}, users=${U_AFTER}"
echo "Restore RTO : ${ELAPSED}s / ${RTO_SECONDS}s (${RTO_MINUTES} min)"
echo "Backup RPO  : ${AGE_TEXT} / ${RPO_SECONDS}s (${RPO_HOURS} hours)"

if [ "$FAILS" -eq 0 ]; then
  echo "DRILL RESULT: PASS"
else
  echo "DRILL RESULT: FAIL (${FAILS} step(s) failed)"
  exit 1
fi
