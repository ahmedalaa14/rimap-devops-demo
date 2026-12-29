#!/usr/bin/env bash
# install-site.sh — Idempotent RIMAP client site provisioning script
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "[1/5] Checking prerequisites (docker, docker compose, openssl, curl)..."
for bin in docker openssl curl; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "ERROR: Required binary '$bin' not found." >&2
    exit 1
  fi
done
docker compose version >/dev/null

echo "[2/5] Checking disk space..."
USED_PCT=$(df -P . | awk 'NR==2 {for(i=1;i<=NF;i++) if($i ~ /%$/) {gsub("%","",$i); print $i; exit}}')
FREE_PCT=$(( 100 - ${USED_PCT:-0} ))
echo "Available disk space: ${FREE_PCT}%"
if [ "$FREE_PCT" -lt 15 ]; then
  echo "ERROR: Less than 15% free disk space. Free up space before installing." >&2
  exit 1
fi

echo "[3/5] Ensuring .env configuration exists..."
if [ ! -f .env ]; then
  cp .env.example .env
  echo "Created .env from .env.example — remember to update secrets before production!"
fi
# shellcheck disable=SC1091
source .env

echo "[4/5] Ensuring TLS certificates exist for Nginx..."
mkdir -p nginx/certs backups/local backups/external_disk
if [ ! -f nginx/certs/server.crt ] || [ ! -f nginx/certs/server.key ]; then
  openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout nginx/certs/server.key \
    -out nginx/certs/server.crt \
    -subj "/CN=rimap-site.local/O=RIMAP-Plant" >/dev/null 2>&1
  chmod 600 nginx/certs/server.key
  echo "Generated self-signed LAN TLS certificate in nginx/certs/."
fi

echo "[5/5] Starting RIMAP Docker Compose stack..."
docker compose up -d --build

echo "Waiting for backend /health endpoint..."
for attempt in $(seq 1 30); do
  if curl -fsS "http://localhost:${HTTP_PORT:-8080}/health" >/dev/null 2>&1; then
    echo "SUCCESS: RIMAP stack is healthy at http://localhost:${HTTP_PORT:-8080}"
    exit 0
  fi
  echo "  Waiting for /health (attempt ${attempt}/30)..."
  sleep 2
done

echo "WARNING: Stack started, but /health did not respond within 60s. Check: docker compose logs" >&2
exit 1
