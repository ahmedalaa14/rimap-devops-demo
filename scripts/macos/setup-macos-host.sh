#!/usr/bin/env bash
# setup-macos-host.sh — Configure a plant macOS machine (e.g., Mac Mini) for 24/7 RIMAP operation
# Prevents sleep, enables automatic restart after plant power outages, and loads launchd jobs.
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
  echo "NOTE: This script is designed for macOS plant hosts (Darwin)."
  echo "Commands that would be executed on a plant Mac Mini:"
  echo "  sudo pmset -a sleep 0 disksleep 0 displaysleep 0 autorestart 1 womp 1"
  echo "  cp scripts/macos/com.rimap.daily-health.plist ~/Library/LaunchAgents/"
  echo "  launchctl load -w ~/Library/LaunchAgents/com.rimap.daily-health.plist"
  exit 0
fi

echo "[1/2] Configuring macOS power settings for 24/7 industrial operation..."
sudo pmset -a sleep 0 disksleep 0 displaysleep 0 autorestart 1 womp 1

echo "[2/2] Installing launchd agent for daily RIMAP health report..."
mkdir -p "$HOME/Library/LaunchAgents"
cp "$(dirname "$0")/com.rimap.daily-health.plist" "$HOME/Library/LaunchAgents/"
launchctl unload "$HOME/Library/LaunchAgents/com.rimap.daily-health.plist" 2>/dev/null || true
launchctl load -w "$HOME/Library/LaunchAgents/com.rimap.daily-health.plist"

echo "SUCCESS: macOS plant host configured for 24/7 RIMAP operation."
