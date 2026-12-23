# degoog

Search aggregator with plugins. Runs alongside SearXNG.

**URLs:** `https://search.williampring.ca` · LAN `http://<node>:30882` (container 4444)

**Storage:** Local-path PVC `degoog-data` → `/app/data`

**Secrets:** OpenBao `homelab/degoog` → `DEGOOG_SETTINGS_PASSWORDS`, `DEGOOG_VALKEY_URL` (`redis://degoog:PASS@192.168.68.103:6379`)

**Auto-sync:** Yes — add OpenBao keys before merging.

## Setup
```bash
# Valkey LXC
ACL SETUSER degoog on >NEWPASS ~* &* +@all
```
Add both secrets to OpenBao `homelab/degoog`, sync in Argo.

## Change secret
```bash
bao kv patch homelab/degoog KEY=…
kubectl -n apps annotate externalsecret degoog-secret force-sync=$(date +%s) --overwrite
kubectl -n apps rollout restart deploy/degoog
```