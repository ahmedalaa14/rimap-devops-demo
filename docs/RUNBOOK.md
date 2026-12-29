# RIMAP Operations & Incident Response Runbook

This runbook covers routine plant-host administration, remote support tunnel operations, alert triage, and disaster recovery procedures for RIMAP condition-monitoring deployments.

---

## 1. Severity Classification

| Status | Meaning | Response SLA |
|--------|---------|--------------|
| **Healthy** | All containers running, telemetry fresh, disk < 75%, TLS cert > 14 days | Routine daily check |
| **Needs attention** | Telemetry delayed (> 10 min), disk 75–89%, or TLS cert ≤ 14 days | Same business day |
| **Critical** | Container down, ArangoDB unreachable, telemetry stalled (> 20 min), disk ≥ 90%, or expired TLS cert | Immediate triage (< 15 min) |

---

## 2. Outbound Remote-Support Tunnel (WSS over TCP 443)

Plant hosts sit behind strict industrial OT/IT firewalls that block inbound connections. Remote support uses an **outbound-only Chisel WebSocket Secure (WSS) tunnel** on port `443`.

### Enable or Restart Tunnel on a Plant Host
```bash
docker compose --profile tunnel up -d remote-tunnel
docker logs --tail 50 rimap-remote-tunnel
```

### Verify Connectivity from the Cloud Relay
- SSH to plant host through reverse tunnel port `10022`:
  ```bash
  ssh -p 10022 rimap@127.0.0.1
  ```
- Inspect plant dashboard through reverse HTTP tunnel port `18080`:
  ```bash
  curl -fsS http://127.0.0.1:18080/health
  ```

---

## 3. Incident Playbooks

### 3.1 Backend `/health` Failing or `RimapDatabaseErrors` Alert
1. Check container states and recent logs:
   ```bash
   docker compose ps
   docker compose logs --tail 100 arangodb backend
   ```
2. Verify ArangoDB authentication and readiness:
   ```bash
   source .env
   docker exec rimap-arangodb arangosh \
     --server.endpoint tcp://127.0.0.1:8529 \
     --server.username root \
     --server.password "$ARANGO_ROOT_PASSWORD" \
     --javascript.execute-string "db._version()"
   ```
3. Restart backend if ArangoDB recovered after a host reboot:
   ```bash
   docker compose restart backend
   ```

### 3.2 `RimapNoNewMeasurements` or `RimapGatewayOffline` Alert
1. Confirm the gateway simulator / plant IoT gateway container is running:
   ```bash
   docker compose logs --tail 50 gateway-simulator
   ```
2. Verify ingestion endpoint directly:
   ```bash
   curl -fsS http://localhost:8080/api/site-status
   ```
3. If the plant network link to hardware Modbus/MQTT gateways is down, coordinate with the site contact listed in [SITE_REGISTRY.md](SITE_REGISTRY.md).

### 3.3 Disk Usage Exceeds 75% / 90%
1. Check Docker disk usage and local backup folder size:
   ```bash
   docker system df
   du -sh backups/local backups/external_disk
   ```
2. Verify backup retention cleanup ran (`./scripts/backup-arangodb.sh`) and prune unused dangling images safely:
   ```bash
   docker image prune -f
   ```

### 3.4 Failed Release Rollout
1. Immediately restore the previous verified tags recorded in `.last_release`:
   ```bash
   ./scripts/rollback.sh
   ```
2. Confirm `/health` and `/api/site-status` return `Healthy` and log the incident before re-attempting deployment.

---

## 4. Backup & Disaster Recovery

- **Nightly backup** (automated via `cron` on Linux or `launchd` on macOS):
  ```bash
  ./scripts/backup-arangodb.sh
  ```
- **Monthly isolated restore drill** (records exact RTO and verified document count in [restore-drill-log.md](restore-drill-log.md)):
  ```bash
  ./scripts/restore-drill.sh
  ```
- **macOS plant host recovery** (ensures 24/7 no-sleep power policy and auto-restart after plant power outages):
  ```bash
  ./scripts/macos/setup-macos-host.sh
  ```
