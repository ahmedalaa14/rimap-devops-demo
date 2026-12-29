#!/usr/bin/env bash
# rollback.sh — Restore previous RIMAP release tags recorded by deploy-release.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ ! -f .last_release ]; then
  echo "ERROR: No .last_release file found. Cannot determine previous version." >&2
  exit 1
fi

# shellcheck disable=SC1091
source .last_release
# shellcheck disable=SC1091
source .env

PREV_BACKEND_TAG="${PREV_BACKEND_TAG:-}"
PREV_FRONTEND_TAG="${PREV_FRONTEND_TAG:-}"
if [ -z "$PREV_BACKEND_TAG" ] || [ -z "$PREV_FRONTEND_TAG" ]; then
  echo "ERROR: .last_release is missing PREV_BACKEND_TAG or PREV_FRONTEND_TAG." >&2
  exit 1
fi

echo "=== Rolling back RIMAP to backend=${PREV_BACKEND_TAG}, frontend=${PREV_FRONTEND_TAG} ==="

sed -i.bak "s/^BACKEND_TAG=.*/BACKEND_TAG=${PREV_BACKEND_TAG}/" .env
sed -i.bak "s/^FRONTEND_TAG=.*/FRONTEND_TAG=${PREV_FRONTEND_TAG}/" .env
rm -f .env.bak

docker compose up -d backend frontend
if docker ps --format '{{.Names}}' | grep -q '^rimap-nginx$'; then
  docker compose restart nginx
fi

for attempt in $(seq 1 15); do
  if curl -fsS "http://localhost:${HTTP_PORT:-8080}/health" >/dev/null 2>&1; then
    echo "SUCCESS: Rollback complete and service is healthy."
    exit 0
  fi
  echo "  Rollback health check attempt ${attempt}/15..."
  sleep 2
done

echo "ERROR: Service still unhealthy after rollback. Escalate using docs/RUNBOOK.md." >&2
exit 1
