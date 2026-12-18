# Wealthfolio

Portfolio tracker. `https://wealthfolio.williampring.ca` (Tailscale only).

- Manifests: `kubernetes/apps/apps/wealthfolio/`, namespace `apps`. On the auto-sync allow-list: merging deploys, so add any new OpenBao key before merging. Not automerged: Renovate PRs wait for your review (no backup, DB migrations).
- Storage: SQLite on a local-path PVC. Not NFS, because SQLite's WAL mode breaks on network filesystems. **Not backed up.**
- Secret: OpenBao `homelab/wealthfolio` → `WF_SECRET_KEY`, `WF_AUTH_PASSWORD_HASH`

## Setup
1. Cloudflare DNS: `wealthfolio` → master's Tailscale IP, grey cloud.
2. Make the key: OpenBao UI → Tools → Random → 32 bytes, base64. It must be exactly 32 bytes.
3. Make the password hash on your own machine:
   ```bash
   read -rs -p "Password: " PW; echo
   printf '%s' "$PW" | argon2 "$(openssl rand -hex 8)" -id -e; unset PW
   ```
   Paste it as printed (`$argon2id$…`). The `$$` doubling in upstream docs is for Docker Compose only.
4. Save both keys in OpenBao **before** syncing. Then sync in Argo and log in.
5. In the app: base currency CAD, one account per type (TFSA, RRSP, FHSA…), and use Yahoo symbols (`XEQT.TO`, not `XEQT`).

Changing a secret later: use `bao kv patch` (`put` wipes the other key), then force-sync and restart:
```bash
sudo k3s kubectl -n apps annotate externalsecret wealthfolio-secret force-sync=$(date +%s) --overwrite
sudo k3s kubectl -n apps rollout restart deploy/wealthfolio
```
Changing `WF_SECRET_KEY` logs you out and makes saved provider API keys unreadable.

## Backups
Not done yet. For now: Settings → Exports. To copy the DB file, scale to 0 first (a live WAL copy can be corrupt).

## Gotchas
- CrashLoop on first sync: a secret is missing or the key isn't 32 bytes. Check the logs.
- Login does nothing: `WF_CORS_ALLOW_ORIGINS` must match the URL exactly (no trailing slash).
- No price for a holding: add the `.TO` suffix (TSX) or `.V` (TSXV).
