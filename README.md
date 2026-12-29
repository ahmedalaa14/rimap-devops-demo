# RIMAP DevOps Reference Platform (`rimap-devops-demo`)

[![RIMAP DevOps CI/CD Pipeline](https://github.com/ahmedalaa14/rimap-devops-demo/actions/workflows/ci-cd.yml/badge.svg)](https://github.com/ahmedalaa14/rimap-devops-demo/actions/workflows/ci-cd.yml)

A production-inspired DevOps portfolio project modeled directly on **RIMAP's Industrial IoT Condition Monitoring architecture**: Dockerized plant deployments (macOS hosts behind industrial firewalls) + Linux cloud server, ArangoDB backups & restore drills, daily health reporting, outbound WSS-over-443 remote support tunnels, Prometheus/Grafana monitoring, end-to-end CI/CD with GHCR image delivery, and operational runbooks.

---

## Architecture Overview

```text
[Plant IoT Gateways (Modbus / MQTT / WS)]
                 │
                 ▼
┌──────────────────────────────────────────────────────────┐
│  Plant Host (macOS / Linux) — Docker Compose Stack       │
│                                                          │
│  [Nginx Reverse Proxy :80/:443 (TLS)]                    │
│       ├──► [Frontend Dashboard (Real-Time Telemetry UI)] │
│       └──► [Node.js / Express Backend API :3000]         │
│                      │                                   │
│                      ▼                                   │
│             [ArangoDB 3.11 :8529]                        │
│                      │                                   │
│  [Outbound WSS Tunnel :443] ───► Cloud Support Relay     │
└──────────────────────────────────────────────────────────┘
                 │
     ┌───────────┴───────────┐
     ▼                       ▼
[Nightly arangodump]   [Daily Health Report]
 -> Local + Ext Disk    -> Healthy / Needs attention / Critical
 -> Monthly Drill       -> Telegram / Webhook / healthchecks.io
```

---

## Live Deployment Screenshots

All screenshots below were captured from a live deployment of the full Docker Compose stack (`docker-compose.yml` + `docker-compose.monitoring.yml`) running on an Ubuntu cloud server.

### 1. Real-Time Condition Monitoring Dashboard (`http://localhost:8080`)
Live telemetry streamed from the industrial IoT gateway simulator through Nginx and Express into ArangoDB, with automated `Healthy` / `Needs attention` / `Critical` site classification:

![RIMAP Edge Monitor Dashboard](docs/screenshots/dashboard.png)

### 2. Grafana Live Plant Telemetry & Prometheus Monitoring (`:3001` / `:9090`)
Grafana dashboard visualizing live Prometheus metrics scraped from `rimap-backend`:

![Grafana Live Condition Monitoring Dashboard](docs/screenshots/grafana-dashboard.png)

Prometheus target health (`rimap-backend` `UP`) and loaded alerting rules (`RimapNoNewMeasurements`, `RimapGatewayOffline`, `RimapDatabaseErrors`):

![Prometheus Scrape Targets](docs/screenshots/prometheus-targets.png)

![Prometheus Alert Rules](docs/screenshots/prometheus-alerts.png)

### 3. Live Stack Health Report, Nightly ArangoDB Backup & Isolated Restore Drill
Verified output from `docker compose ps`, `scripts/daily-health-report.sh`, `scripts/backup-arangodb.sh`, and `scripts/restore-drill.sh` (restoring into an isolated ArangoDB container with SHA-256 checksum verification and 7s RTO):

![Live Stack Health, Backup, and Restore Drill Output](docs/screenshots/ops-dr-terminal.png)

---

## Mapping to RIMAP DevOps Responsibilities

| Responsibility | Implemented In |
|---|---|
| Docker Compose stack (Frontend, Express API, ArangoDB, Nginx) | [`docker-compose.yml`](docker-compose.yml), [`backend/`](backend/), [`frontend/`](frontend/), [`nginx/`](nginx/) |
| Outbound WSS over port 443 remote-support tunnel | [`docker-compose.yml`](docker-compose.yml) (`--profile tunnel`), [`docs/RUNBOOK.md`](docs/RUNBOOK.md) |
| Controlled releases, checklists & rollback | [`scripts/deploy-release.sh`](scripts/deploy-release.sh), [`scripts/rollback.sh`](scripts/rollback.sh), [`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md) |
| Daily health report (`Healthy` / `Needs attention` / `Critical`) | [`scripts/daily-health-report.sh`](scripts/daily-health-report.sh) |
| Real-time monitoring (Prometheus, Grafana, Uptime Kuma) | [`docker-compose.monitoring.yml`](docker-compose.monitoring.yml), [`monitoring/`](monitoring/) |
| Nightly ArangoDB backups + external disk sync + heartbeat | [`scripts/backup-arangodb.sh`](scripts/backup-arangodb.sh) |
| Monthly restore drill with RTO & integrity logging | [`scripts/restore-drill.sh`](scripts/restore-drill.sh) -> [`docs/restore-drill-log.md`](docs/restore-drill-log.md) |
| Linux cloud server hardening (UFW, SSH, cron) | [`scripts/server-hardening.sh`](scripts/server-hardening.sh) |
| macOS plant host admin (`pmset` & `launchd`) | [`scripts/macos/setup-macos-host.sh`](scripts/macos/setup-macos-host.sh), [`scripts/macos/com.rimap.daily-health.plist`](scripts/macos/com.rimap.daily-health.plist) |
| CI/CD pipeline (lint, unit tests, E2E stack + DR drill, GHCR CD) | [`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml) |
| Runbooks, site registry & weekly disk rotation | [`docs/RUNBOOK.md`](docs/RUNBOOK.md), [`docs/SITE_REGISTRY.md`](docs/SITE_REGISTRY.md) |

---

## CI/CD Pipeline Stages

Every push to `main`, version tag (`v*`), and pull request executes the full [GitHub Actions CI/CD workflow](.github/workflows/ci-cd.yml):

1. **Lint & Validate (`lint-and-validate`)**: Runs `shellcheck` across all Linux/macOS operational scripts, verifies `.env.example` shell compatibility, compiles Python gateway code, validates Docker Compose base + monitoring + tunnel overlays, validates Prometheus configuration & alert rules via `promtool`, and tests Nginx configuration.
2. **Backend Unit & API Tests (`test-backend`)**: Installs dependencies and executes health-evaluation and Express endpoint validation tests.
3. **Container Image Builds (`build-images`)**: Builds `rimap-backend`, `rimap-frontend`, and `rimap-gateway-sim` Docker images.
4. **Live End-to-End Integration & DR Smoke Test (`integration-smoke-test`)**: Provisions the live Docker Compose stack with `./scripts/install-site.sh`, verifies live IoT telemetry ingestion through Nginx HTTP/HTTPS, checks Prometheus `/metrics`, executes `./scripts/daily-health-report.sh`, runs a live ArangoDB backup (`./scripts/backup-arangodb.sh --skip-heartbeat`), and completes a live isolated restore drill (`./scripts/restore-drill.sh`).
5. **Continuous Delivery (`publish-ghcr`)**: On pushes to `main` and `v*` tags, builds and publishes versioned multi-tag container images (`rimap-backend`, `rimap-frontend`, `rimap-gateway-sim`) to **GitHub Container Registry (`ghcr.io`)** and uploads the verified release manifest bundle.

---

## Quick Start

```bash
git clone https://github.com/ahmedalaa14/rimap-devops-demo.git
cd rimap-devops-demo

# 1. Install & start the full RIMAP stack (generates .env and LAN TLS certs automatically)
./scripts/install-site.sh

# 2. Open the live condition-monitoring dashboard
#    http://localhost:8080  (or https://localhost:8443)

# 3. Run the daily site health report
./scripts/daily-health-report.sh

# 4. Run a nightly ArangoDB backup + isolated restore drill
./scripts/backup-arangodb.sh
./scripts/restore-drill.sh

# 5. Optional: start Prometheus (:9090), Grafana (:3001), and Uptime Kuma (:3002)
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d

# 6. Optional: enable the outbound WSS remote-support tunnel
docker compose --profile tunnel up -d
```
