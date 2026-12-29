#!/usr/bin/env bash
# server-hardening.sh — Baseline security & maintenance setup for RIMAP Linux cloud server
# Review before running on a live host (requires root/sudo).
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this script with sudo on your Linux cloud server." >&2
  exit 1
fi

echo "[1/4] Configuring UFW firewall (deny incoming, allow 22/80/443)..."
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH'
ufw allow 80/tcp comment 'HTTP / ACME Let'\''s Encrypt'
ufw allow 443/tcp comment 'HTTPS & WSS Remote Support Tunnel'
ufw --force enable

echo "[2/4] Hardening SSH daemon (disable root login & password auth)..."
cat > /etc/ssh/sshd_config.d/99-rimap-hardening.conf <<'EOF'
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
EOF
if sshd -t; then
  systemctl reload ssh 2>/dev/null || systemctl reload sshd
else
  echo "ERROR: sshd configuration validation failed; aborting reload." >&2
  exit 1
fi

echo "[3/4] Installing cron jobs for nightly backups & daily health report..."
cat > /etc/cron.d/rimap-ops <<'EOF'
# Nightly ArangoDB backup at 02:00 UTC
0 2 * * * rimap /opt/rimap/scripts/backup-arangodb.sh >> /var/log/rimap-backup.log 2>&1
# Daily site health report at 07:00 UTC
0 7 * * * rimap /opt/rimap/scripts/daily-health-report.sh >> /var/log/rimap-health.log 2>&1
EOF
chmod 644 /etc/cron.d/rimap-ops

echo "[4/4] Done. Verify UFW status with: ufw status verbose"
