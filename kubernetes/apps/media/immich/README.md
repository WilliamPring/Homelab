# Immich

Photo/video backup from iPhone. Two Argo apps: `immich-prereqs` then `immich`. Runs on 32GB worker only.

**URLs:** `https://immich.williampring.ca` · LAN `http://192.168.68.62:30041`

**Storage:** Photos NFS TrueNAS `192.168.68.106:/mnt/tank/photos/immich` · Postgres on its own LXC `immich-db-pg19`
`192.168.68.10` (Postgres 19 + VectorChord): `docs/runbooks/immich-db-lxc.md`

**Secrets:** OpenBao `homelab/immich` → `REDIS_PASSWORD`, `DB_PASSWORD`

**Version pin:** `values.yaml` → `controllers.main.containers.main.image.tag` (one tag for server + ML)

## Setup
```bash
kubectl label node k3s-worker-01 immich-node=true --overwrite
```
1. Database: the `immich-db` LXC, `docs/runbooks/immich-db-lxc.md` part 1 (it also puts `DB_PASSWORD` in OpenBao)
2. Add `REDIS_PASSWORD` to OpenBao `homelab/immich`
3. NFS export of the photos dataset (TrueNAS `tank/photos/immich`), rw, root not squashed
4. Sync `immich-prereqs`, then `immich`
5. Create admin account in browser, enable backup on phone

## Upgrade
```bash
# on pve-b, BEFORE syncing: snapshot the database LXC (docs/runbooks/immich-db-lxc.md → Upgrades)
pct snapshot <vmid> pre-immich-<version>
```
Immich also dumps the database every night into `backups/` in the library.
Migrations are one-way. Read release notes for every version crossed.

## Reset admin password
```bash
kubectl exec -n media deploy/immich-server -- immich-admin reset-admin-password
```