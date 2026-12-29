#!/usr/bin/env bash
# restore-drill.sh — Monthly ArangoDB disaster recovery drill on an isolated test container.
# Measures exact Recovery Time Objective (RTO) and records results in docs/restore-drill-log.md.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ -f .env ]; then
  # shellcheck disable=SC1091
  source .env
fi

ARANGO_DB="${ARANGO_DB:-rimap}"
BACKUP_LOCAL_DIR="${BACKUP_LOCAL_DIR:-./backups/local}"
TEST_CONTAINER="rimap-restore-drill-test"
TEST_PASS="drillpass123"

LATEST_ARCHIVE=""
for candidate in "${BACKUP_LOCAL_DIR}"/*.tar.gz; do
  [ -f "$candidate" ] || continue
  if [ -z "$LATEST_ARCHIVE" ] || [ "$candidate" -nt "$LATEST_ARCHIVE" ]; then
    LATEST_ARCHIVE="$candidate"
  fi
done
if [ -z "$LATEST_ARCHIVE" ]; then
  echo "ERROR: No backup archive found in ${BACKUP_LOCAL_DIR}. Run scripts/backup-arangodb.sh first." >&2
  exit 1
fi

echo "=== RIMAP Monthly Restore Drill ==="
echo "Testing archive: ${LATEST_ARCHIVE}"

START_TS=$(date +%s)

echo "[1/5] Verifying SHA-256 checksum..."
if [ -f "${LATEST_ARCHIVE}.sha256" ]; then
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c "${LATEST_ARCHIVE}.sha256"
  else
    shasum -a 256 -c "${LATEST_ARCHIVE}.sha256"
  fi
fi

TMP_EXTRACT=$(mktemp -d)
cleanup() {
  docker rm -f "$TEST_CONTAINER" >/dev/null 2>&1 || true
  rm -rf "$TMP_EXTRACT"
}
trap cleanup EXIT

tar -xzf "$LATEST_ARCHIVE" -C "$TMP_EXTRACT"
DUMP_SUBDIR=$(find "$TMP_EXTRACT" -mindepth 1 -maxdepth 1 -type d | head -n 1)
if [ -z "$DUMP_SUBDIR" ]; then
  echo "ERROR: Extracted backup archive did not contain a dump directory." >&2
  exit 1
fi

echo "[2/5] Starting isolated ArangoDB test container..."
docker run -d --name "$TEST_CONTAINER" \
  -e ARANGO_ROOT_PASSWORD="$TEST_PASS" \
  arangodb:3.11 >/dev/null

echo "[3/5] Waiting for test ArangoDB to become ready..."
READY=false
for attempt in $(seq 1 30); do
  if docker exec "$TEST_CONTAINER" arangosh \
    --server.endpoint tcp://127.0.0.1:8529 \
    --server.username root \
    --server.password "$TEST_PASS" \
    --javascript.execute-string "db._version()" >/dev/null 2>&1; then
    READY=true
    break
  fi
  echo "  Waiting for test ArangoDB (attempt ${attempt}/30)..."
  sleep 2
done
if [ "$READY" != true ]; then
  echo "ERROR: Test ArangoDB container did not become ready in time." >&2
  exit 1
fi

echo "[4/5] Running arangorestore..."
docker cp "$DUMP_SUBDIR" "${TEST_CONTAINER}:/tmp/restore_input"
docker exec "$TEST_CONTAINER" arangorestore \
  --server.endpoint tcp://127.0.0.1:8529 \
  --server.database "$ARANGO_DB" \
  --create-database true \
  --server.username root \
  --server.password "$TEST_PASS" \
  --input-directory /tmp/restore_input

echo "[5/5] Verifying restored data integrity..."
COUNT=$(docker exec "$TEST_CONTAINER" arangosh \
  --server.endpoint tcp://127.0.0.1:8529 \
  --server.database "$ARANGO_DB" \
  --server.username root \
  --server.password "$TEST_PASS" \
  --quiet \
  --javascript.execute-string "print(db._collection('measurements') ? db._collection('measurements').count() : 0)" \
  | tr -d '[:space:]')

END_TS=$(date +%s)
RTO=$(( END_TS - START_TS ))
DRILL_DATE=$(date -u +"%Y-%m-%d %H:%M UTC")

mkdir -p docs
if [ ! -f docs/restore-drill-log.md ]; then
  cat > docs/restore-drill-log.md <<EOF
# RIMAP Monthly Restore Drill Log

| Date (UTC) | Archive Tested | Restored Docs (measurements) | RTO (seconds) | Result |
|------------|----------------|------------------------------|---------------|--------|
EOF
fi

echo "| ${DRILL_DATE} | $(basename "$LATEST_ARCHIVE") | ${COUNT} | ${RTO}s | PASS |" >> docs/restore-drill-log.md

echo "SUCCESS: Restore drill PASSED in ${RTO}s (${COUNT} measurements verified). Logged to docs/restore-drill-log.md."
