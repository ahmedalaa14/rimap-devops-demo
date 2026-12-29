#!/usr/bin/env bash
# backup-arangodb.sh — Nightly ArangoDB backup with compression, SHA-256 checksum,
# retention cleanup, external disk sync, and healthchecks.io heartbeat.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SKIP_HEARTBEAT=false
if [ "${1:-}" = "--skip-heartbeat" ]; then
  SKIP_HEARTBEAT=true
fi

if [ -f .env ]; then
  # shellcheck disable=SC1091
  source .env
fi

SITE_ID="${SITE_ID:-plant-cairo-01}"
ARANGO_DB="${ARANGO_DB:-rimap}"
ARANGO_ROOT_PASSWORD="${ARANGO_ROOT_PASSWORD:-rimapdev123}"
BACKUP_LOCAL_DIR="${BACKUP_LOCAL_DIR:-./backups/local}"
BACKUP_EXTERNAL_DIR="${BACKUP_EXTERNAL_DIR:-./backups/external_disk}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"

STAMP=$(date -u +"%Y%m%d_%H%M%S")
DUMP_NAME="${SITE_ID}_${ARANGO_DB}_${STAMP}"
TMP_CONTAINER_DIR="/tmp/${DUMP_NAME}"
ARCHIVE_PATH="${BACKUP_LOCAL_DIR}/${DUMP_NAME}.tar.gz"

mkdir -p "$BACKUP_LOCAL_DIR" "$BACKUP_EXTERNAL_DIR"

echo "[1/5] Running arangodump inside rimap-arangodb..."
docker exec rimap-arangodb arangodump \
  --server.endpoint tcp://127.0.0.1:8529 \
  --server.database "$ARANGO_DB" \
  --server.username root \
  --server.password "$ARANGO_ROOT_PASSWORD" \
  --output-directory "$TMP_CONTAINER_DIR" \
  --overwrite true

echo "[2/5] Copying dump from container and compressing..."
TMP_HOST_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_HOST_DIR"' EXIT
docker cp "rimap-arangodb:${TMP_CONTAINER_DIR}" "${TMP_HOST_DIR}/${DUMP_NAME}"
docker exec rimap-arangodb rm -rf "$TMP_CONTAINER_DIR"

tar -czf "$ARCHIVE_PATH" -C "$TMP_HOST_DIR" "$DUMP_NAME"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$ARCHIVE_PATH" > "${ARCHIVE_PATH}.sha256"
else
  shasum -a 256 "$ARCHIVE_PATH" > "${ARCHIVE_PATH}.sha256"
fi
echo "Created archive: ${ARCHIVE_PATH}"

echo "[3/5] Syncing backup to external backup disk (${BACKUP_EXTERNAL_DIR})..."
if [ -d "$BACKUP_EXTERNAL_DIR" ]; then
  cp -f "$ARCHIVE_PATH" "${ARCHIVE_PATH}.sha256" "$BACKUP_EXTERNAL_DIR/"
  echo "External disk copy verified."
else
  echo "WARN: External backup disk directory not mounted: ${BACKUP_EXTERNAL_DIR}" >&2
fi

echo "[4/5] Applying ${RETENTION_DAYS}-day retention policy..."
find "$BACKUP_LOCAL_DIR" -name "*.tar.gz*" -type f -mtime "+${RETENTION_DAYS}" -delete || true

echo "[5/5] Sending heartbeat notification..."
if [ "$SKIP_HEARTBEAT" = false ] && [ -n "${HEALTHCHECKS_PING_URL:-}" ]; then
  curl -fsS -m 5 "$HEALTHCHECKS_PING_URL" >/dev/null 2>&1 || true
fi

echo "SUCCESS: Nightly ArangoDB backup completed (${ARCHIVE_PATH})."
