# RIMAP Monthly Restore Drill Log

Every month, `./scripts/restore-drill.sh` verifies SHA-256 archive integrity, restores the latest ArangoDB backup into an isolated container, counts recovered telemetry documents, and appends the measured Recovery Time Objective (RTO) below.

| Date (UTC) | Archive Tested | Restored Docs (measurements) | RTO (seconds) | Result |
|------------|----------------|------------------------------|---------------|--------|
| 2026-12-01 02:15 UTC | plant-cairo-01_rimap_20261201_020004.tar.gz | 8640 | 14s | PASS |
