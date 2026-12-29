# RIMAP Controlled Release Checklist

Use this checklist for every production or plant-host release to ensure predictable rollouts and rapid rollback capability.

---

## 1. Pre-Release Verification (CI/CD Gate)
- [ ] All GitHub Actions CI/CD jobs are green on `main` / release tag (`lint-and-validate`, `test-backend`, `build-images`, `integration-smoke-test`, `publish-ghcr`).
- [ ] Release version follows Semantic Versioning (`vMAJOR.MINOR.PATCH`).
- [ ] Release notes summarize configuration changes, schema migrations, and rollback impact.
- [ ] Plant maintenance window confirmed with the primary site contact in [SITE_REGISTRY.md](SITE_REGISTRY.md).

## 2. Pre-Deployment Host Checks
- [ ] Run `./scripts/daily-health-report.sh` and confirm baseline site status is `Healthy`.
- [ ] Confirm ≥ 20% free disk space on the target host (`df -h`).
- [ ] Confirm remote-support tunnel (`rimap-remote-tunnel`) or direct SSH access is healthy.
- [ ] Confirm external backup disk is mounted if deploying on an edge plant host.

## 3. Controlled Rollout
- [ ] Execute controlled rollout script (automatically records `.last_release` and triggers a pre-deploy ArangoDB backup):
  ```bash
  ./scripts/deploy-release.sh v1.1.0
  ```
- [ ] Verify `/health` returns `{"status":"ok","database":"connected"}`.
- [ ] Verify `/api/site-status` returns `Healthy` with live gateway telemetry advancing.
- [ ] Verify `/metrics` is scraped cleanly by Prometheus (`http://localhost:9090/targets`).

## 4. Rollback Criteria & Execution
Trigger an immediate rollback if any of the following occur within 15 minutes of deployment:
- `/health` fails or returns HTTP `503`.
- New measurements stop ingesting (`RimapNoNewMeasurements`).
- Repeated ArangoDB errors (`RimapDatabaseErrors`).

Execute rollback:
```bash
./scripts/rollback.sh
```

## 5. Post-Release Closure
- [ ] Update the deployed version column in [SITE_REGISTRY.md](SITE_REGISTRY.md).
- [ ] Archive deployment confirmation and close the change ticket.
