# Actual Budget

Envelope budgeting. Browser app, server only stores/syncs the budget file.

**URLs:** `https://actual.williampring.ca` · LAN `http://<node>:30506`

**Storage:** NFS `192.168.68.50:/data/actual` — your entire financial history

**Secrets:** None. Server password set in browser on first run.

## Setup
```bash
# NFS box
mkdir -p /data/actual && chown -R 1000:1000 /data/actual
```
1. Sync in Argo, open URL, create server password
2. Import budget or create new
3. Leave end-to-end encryption off (backup safety)

## Backups
**Not automated.** Export Settings → Export data after month-end cleanup.

## Upgrades
Versions by date (`26.10.0` = Oct 2026). Export before upgrading (file migrations).