# RIMAP Site Registry & Backup Disk Rotation Log

## Deployed Sites Inventory

| Site ID | Client / Plant | Host OS | Deployed Version | Tunnel Endpoint | Primary Contact |
|---------|----------------|---------|------------------|-----------------|-----------------|
| `cloud-prod-01` | RIMAP Central Cloud (Linux) | Ubuntu 24.04 LTS | `v1.0.0` | Direct HTTPS (443) | DevOps Team |
| `plant-cairo-01` | Cairo Cement Plant - Kiln Line 2 | macOS (Mac Mini M2) | `v1.0.0` | `wss://support.rimap-cloud.example.com:443` | Eng. Tarek (Plant IT) |
| `plant-alex-02` | Alexandria Steel Mill - Mill 1 | macOS (Mac Mini M2) | `v1.0.0` | `wss://support.rimap-cloud.example.com:443` | Eng. Mona (Maintenance) |
| `plant-jubail-01` | Jubail Petrochemical - Compressor A | macOS (Mac Mini M2) | `v1.0.0` | `wss://support.rimap-cloud.example.com:443` | Eng. Khalid (Plant Ops) |

## Weekly Office Backup Disk Rotation (3-2-1 Strategy)

We rotate 3 encrypted external drives (**Disk A**, **Disk B**, **Disk C**) weekly so that at least one recent copy is always stored **off-site / offline** (protecting against ransomware, fire, or hardware failure).

| Week | Active Connected Disk | In-Office Safe Disk | Off-Site Disk | Verified By |
|------|-----------------------|---------------------|---------------|-------------|
| Week 1 | Disk A | Disk B | Disk C | Junior DevOps |
| Week 2 | Disk B | Disk C | Disk A | Junior DevOps |
| Week 3 | Disk C | Disk A | Disk B | Junior DevOps |
