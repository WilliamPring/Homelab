# Karakeep

Bookmarks with archived copies. One pod, three containers (karakeep, chrome, meilisearch).

**URLs:** `https://karakeep.williampring.ca` · LAN `http://<node>:30300`

**Storage:** DB + pages NFS `/data/karakeep` (precious) · Search index local-path `/meili_data` (rebuildable)

**Secrets:** OpenBao `homelab/karakeep` → `NEXTAUTH_SECRET`, `MEILI_MASTER_KEY` (both containers use same key)

**Auto-sync:** Yes — add OpenBao keys before merging.

## Setup
```bash
# NFS box
mkdir -p /data/karakeep && chown -R 1000:1000 /data/karakeep

# Generate secrets
openssl rand -base64 36                    # NEXTAUTH_SECRET
openssl rand -base64 36 | tr -dc 'A-Za-z0-9'  # MEILI_MASTER_KEY
```
Add both to OpenBao `homelab/karakeep`, sync in Argo, create admin account.

## Close signups
Add `DISABLE_SIGNUPS: "true"` to karakeep container env.