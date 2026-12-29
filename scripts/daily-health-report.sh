#!/usr/bin/env bash
# daily-health-report.sh — Classifies a RIMAP site as Healthy, Needs attention, or Critical
# and dispatches alerts via Telegram / Webhook / Email + healthchecks.io heartbeat.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ -f .env ]; then
  # shellcheck disable=SC1091
  source .env
fi

SITE_ID="${SITE_ID:-plant-cairo-01}"
SITE_NAME="${SITE_NAME:-Cairo Cement Plant - Kiln Line 2}"
HTTP_PORT="${HTTP_PORT:-8080}"
DISK_WARN_PCT="${DISK_WARN_PCT:-75}"
DISK_CRIT_PCT="${DISK_CRIT_PCT:-90}"
CERT_WARN_DAYS="${CERT_WARN_DAYS:-14}"

STATUS="Healthy"
ISSUES=()

escalate() {
  local level="$1"
  local msg="$2"
  ISSUES+=("[$level] $msg")
  if [ "$level" = "Critical" ]; then
    STATUS="Critical"
  elif [ "$level" = "Needs attention" ] && [ "$STATUS" != "Critical" ]; then
    STATUS="Needs attention"
  fi
}

# 1. Check disk usage (portable across Linux & macOS even with long device names)
DISK_USED=$(df -P / | awk 'NR==2 {for(i=1;i<=NF;i++) if($i ~ /%$/) {gsub("%","",$i); print $i; exit}}')
DISK_USED="${DISK_USED:-0}"
if [ "$DISK_USED" -ge "$DISK_CRIT_PCT" ]; then
  escalate "Critical" "Root disk usage at ${DISK_USED}% (threshold ${DISK_CRIT_PCT}%)"
elif [ "$DISK_USED" -ge "$DISK_WARN_PCT" ]; then
  escalate "Needs attention" "Root disk usage at ${DISK_USED}% (threshold ${DISK_WARN_PCT}%)"
fi

# 2. Check core Docker containers
EXPECTED_CONTAINERS=(rimap-arangodb rimap-backend rimap-frontend rimap-nginx rimap-gateway-sim)
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  for c in "${EXPECTED_CONTAINERS[@]}"; do
    state=$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null || echo "missing")
    if [ "$state" != "running" ]; then
      escalate "Critical" "Container '${c}' state is '${state}'"
    fi
  done
else
  escalate "Needs attention" "Docker daemon not reachable in current environment"
fi

# 3. Check API & fresh measurements
if SITE_JSON=$(curl -fsS --max-time 5 "http://localhost:${HTTP_PORT}/api/site-status" 2>/dev/null); then
  API_STATUS=$(printf '%s' "$SITE_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('status','Unknown'))" 2>/dev/null || echo "Unknown")
  API_REASON=$(printf '%s' "$SITE_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('reason',''))" 2>/dev/null || echo "")
  if [ "$API_STATUS" = "Critical" ]; then
    escalate "Critical" "API telemetry check: ${API_REASON}"
  elif [ "$API_STATUS" = "Needs attention" ]; then
    escalate "Needs attention" "API telemetry check: ${API_REASON}"
  fi
else
  escalate "Critical" "Backend /api/site-status unreachable on port ${HTTP_PORT}"
fi

# 4. Check TLS certificate expiry
if [ -f nginx/certs/server.crt ] && command -v openssl >/dev/null 2>&1; then
  END_DATE=$(openssl x509 -enddate -noout -in nginx/certs/server.crt | cut -d= -f2)
  END_EPOCH=$(date -d "$END_DATE" +%s 2>/dev/null || date -j -f "%b %d %T %Y %Z" "$END_DATE" +%s 2>/dev/null || echo 0)
  NOW_EPOCH=$(date +%s)
  if [ "$END_EPOCH" -gt 0 ]; then
    DAYS_LEFT=$(( (END_EPOCH - NOW_EPOCH) / 86400 ))
    if [ "$DAYS_LEFT" -le 0 ]; then
      escalate "Critical" "TLS certificate expired!"
    elif [ "$DAYS_LEFT" -le "$CERT_WARN_DAYS" ]; then
      escalate "Needs attention" "TLS certificate expires in ${DAYS_LEFT} days"
    fi
  fi
fi

# Format report
REPORT_TIME=$(date -u +"%Y-%m-%d %H:%M UTC")
REPORT=$(cat <<EOF
========================================
RIMAP DAILY SITE HEALTH REPORT
========================================
Site:      ${SITE_NAME} (${SITE_ID})
Timestamp: ${REPORT_TIME}
Status:    ${STATUS}
Disk Used: ${DISK_USED}%
----------------------------------------
EOF
)

if [ "${#ISSUES[@]}" -eq 0 ]; then
  REPORT+=$'\nAll checks passed. No action required.'
else
  for item in "${ISSUES[@]}"; do
    REPORT+=$'\n- '"${item}"
  done
fi

echo "$REPORT"

# Send Telegram alert if configured
if [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ]; then
  curl -fsS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
    --data-urlencode "text=${REPORT}" >/dev/null || echo "WARN: Telegram dispatch failed" >&2
fi

# Send generic JSON webhook alert if configured
if [ -n "${PUSH_WEBHOOK_URL:-}" ]; then
  WEBHOOK_PAYLOAD=$(python3 -c 'import json,sys; print(json.dumps({"siteId":sys.argv[1],"siteName":sys.argv[2],"status":sys.argv[3],"report":sys.argv[4]}))' \
    "$SITE_ID" "$SITE_NAME" "$STATUS" "$REPORT" 2>/dev/null || true)
  if [ -n "$WEBHOOK_PAYLOAD" ]; then
    curl -fsS -m 5 -X POST -H "Content-Type: application/json" \
      -d "$WEBHOOK_PAYLOAD" "$PUSH_WEBHOOK_URL" >/dev/null || echo "WARN: Webhook dispatch failed" >&2
  fi
fi

# Ping healthchecks.io dead-man's switch if configured
if [ -n "${HEALTHCHECKS_PING_URL:-}" ]; then
  if [ "$STATUS" = "Critical" ]; then
    curl -fsS -m 5 "${HEALTHCHECKS_PING_URL}/fail" >/dev/null 2>&1 || true
  else
    curl -fsS -m 5 "${HEALTHCHECKS_PING_URL}" >/dev/null 2>&1 || true
  fi
fi
