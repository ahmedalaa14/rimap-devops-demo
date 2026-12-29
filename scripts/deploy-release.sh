#!/usr/bin/env bash
# deploy-release.sh — Controlled RIMAP release rollout with pre-flight checks & rollback state
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 <new-version-tag>  (e.g. $0 v1.1.0)" >&2
  exit 1
fi

NEW_TAG="$1"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ ! -f .env ]; then
  echo "ERROR: .env file not found. Run scripts/install-site.sh first." >&2
  exit 1
fi

# shellcheck disable=SC1091
source .env

PREV_BACKEND="${BACKEND_TAG:-v1.0.0}"
PREV_FRONTEND="${FRONTEND_TAG:-v1.0.0}"

echo "=== RIMAP Release Rollout: ${PREV_BACKEND} -> ${NEW_TAG} ==="

echo "[1/5] Saving rollback state to .last_release..."
cat > .last_release <<EOF
PREV_BACKEND_TAG=${PREV_BACKEND}
PREV_FRONTEND_TAG=${PREV_FRONTEND}
DEPLOYED_AT=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF

echo "[2/5] Running pre-deployment ArangoDB backup..."
if docker ps --format '{{.Names}}' | grep -q '^rimap-arangodb$'; then
  ./scripts/backup-arangodb.sh --skip-heartbeat || echo "WARN: Pre-deploy backup skipped or failed."
else
  echo "INFO: rimap-arangodb not running yet; skipping pre-deploy backup."
fi

echo "[3/5] Updating image tags in .env..."
sed -i.bak "s/^BACKEND_TAG=.*/BACKEND_TAG=${NEW_TAG}/" .env
sed -i.bak "s/^FRONTEND_TAG=.*/FRONTEND_TAG=${NEW_TAG}/" .env
rm -f .env.bak

echo "[4/5] Building and rolling out updated containers..."
docker compose up -d --build backend frontend
if docker ps --format '{{.Names}}' | grep -q '^rimap-nginx$'; then
  docker compose restart nginx
fi

echo "[5/5] Verifying post-deployment health..."
for attempt in $(seq 1 20); do
  if curl -fsS "http://localhost:${HTTP_PORT:-8080}/health" >/dev/null 2>&1; then
    echo "SUCCESS: Release ${NEW_TAG} deployed and verified healthy."
    exit 0
  fi
  echo "  Health check attempt ${attempt}/20..."
  sleep 2
done

echo "ERROR: Health check failed after deploying ${NEW_TAG}!" >&2
echo "Run ./scripts/rollback.sh immediately to restore ${PREV_BACKEND}." >&2
exit 1
