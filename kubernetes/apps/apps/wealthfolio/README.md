# Wealthfolio

Portfolio tracker. SQLite on local-path (not NFS, not backed up).

**URL:** `https://wealthfolio.williampring.ca` (Tailscale only)

**Auto-sync:** Yes, NOT automerged (DB migrations, no backup)

**Secrets:** OpenBao `homelab/wealthfolio` → `WF_SECRET_KEY` (32 bytes base64), `WF_AUTH_PASSWORD_HASH` (argon2id)

## Setup
```bash
# Generate keys
openssl rand -base64 32                    # WF_SECRET_KEY
printf '%s' "password" | argon2 "$(openssl rand -hex 8)" -id -e  # WF_AUTH_PASSWORD_HASH
```
Add both to OpenBao `homelab/wealthfolio`, sync in Argo. Login: admin / password.

## Change secret
```bash
bao kv patch homelab/wealthfolio KEY=…
kubectl -n apps annotate externalsecret wealthfolio-secret force-sync=$(date +%s) --overwrite
kubectl -n apps rollout restart deploy/wealthfolio
```

## Backups
Settings → Exports in app. Or scale to 0, copy PVC, scale back up.