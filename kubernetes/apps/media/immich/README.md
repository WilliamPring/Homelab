# Immich

Photo/video backup from iPhone. Two Argo apps: `immich-prereqs` then `immich`. Runs on 32GB worker only.

**URLs:** `https://immich.williampring.ca` · LAN `http://192.168.68.62:30041`

**Storage:** Photos NFS `192.168.68.50:/data/images` · Postgres local disk on worker

**Secrets:** OpenBao `homelab/immich` → `REDIS_PASSWORD` · `immich-db` hand-made secret

**Version pin:** `values.yaml` → `controllers.main.containers.main.image.tag` (one tag for server + ML)

## Setup
```bash
kubectl label node k3s-worker-01 immich-node=true --overwrite
kubectl create secret generic immich-db -n media --from-literal=password='<pw>'
```
1. Add `REDIS_PASSWORD` to OpenBao `homelab/immich`
2. Export `/data/images` rw with `no_root_squash` on NFS box
3. Sync `immich-prereqs`, then `immich`
4. Create admin account in browser, enable backup on phone

## Upgrade
```bash
# Snapshot worker in Proxmox, then dump DB
kubectl exec -n media deploy/immich-postgres -- \
  pg_dumpall --clean --if-exists --username=immich | gzip > immich-db-$(date +%F).sql.gz
```
Migrations are one-way. Read release notes for every version crossed.

## Reset admin password
```bash
kubectl exec -n media deploy/immich-server -- immich-admin reset-admin-password
```