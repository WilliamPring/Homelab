# Immich

Photo and video backup from the iPhone. `https://immich.williampring.ca` (Tailscale), LAN `http://192.168.68.62:30041`.

- Two Argo apps, sync `immich-prereqs` first:
  - `immich-prereqs` (`kubernetes/apps/media/immich-prereqs/`): vector Postgres, NFS library PV/PVC, the NodePort Service, the ExternalSecret
  - `immich` (`kubernetes/apps/media/immich/`): the Helm chart (server + machine learning)
- Everything runs on the 32GB worker (`immich-node: "true"`).
- Photos: NFS `192.168.68.50:/data/images`. Postgres: local disk on the worker, never NFS.
- Postgres must be the vector image (`ghcr.io/immich-app/postgres:16-vectorchord…`). Plain Postgres won't work.
- Redis: the external Valkey at `192.168.68.103` (the chart's valkey is off).
- Secrets: OpenBao `homelab/immich` → `REDIS_PASSWORD`. `immich-db` (DB password) is still hand-made, out of git.
- Ingress: still created by Ansible `tls_ingress`, not Argo.

## Setup
1. Label the worker: `sudo k3s kubectl label node k3s-worker-01 immich-node=true --overwrite`
2. Create the DB secret:
   ```bash
   sudo k3s kubectl create secret generic immich-db -n media --from-literal=password='<pw>'
   ```
3. Save `REDIS_PASSWORD` in OpenBao before syncing (see platform/openbao.md `## Add or change a secret`).
4. File server: export `/data/images` rw with `no_root_squash`, and make it writable by Immich.
5. Cloudflare DNS: `immich` → master's Tailscale IP, grey cloud.
6. Sync `immich-prereqs`, then `immich`. If Argo complains about OCI, add repo `ghcr.io/immich-app/immich-charts` as Helm with Enable OCI ticked.
7. Create the admin account **in the browser**. The phone app can only log in. Then in the app: Settings → Backup → on.

After a worker rebuild, steps 1 and 2 are what's missing.

## Upgrading
The Immich version is `controllers.main.containers.main.image.tag` in `values.yaml` (one tag pins server and ML). Top-level `image.tag` is silently ignored. Renovate opens a `⚠️ db-migration` PR per release.
1. Read the release notes for every version you're crossing.
2. Snapshot the worker in Proxmox and dump the DB:
   ```bash
   sudo k3s kubectl exec -n media deploy/immich-postgres -- \
     pg_dumpall --clean --if-exists --username=immich | gzip > immich-db-$(date +%F).sql.gz
   ```
3. Merge the PR, sync `immich`, and watch `logs deploy/immich-server -f` for "Migrations" then "listening".
4. Check Administration → Server Status, then upload and search once.

Migrations are one-way. The snapshot and dump are your only rollback. Keep this app on manual sync.

## Gotchas
- **Chart 0.13.4 doesn't render on Helm ≥ 4.3.3 / 3.22.2** (Argo v3.6.6 bundles 4.3.3): its `values.schema.json` `$ref`s a
  remote bjw-s schema, which Helm now denies (GHSA-93vf-7wpc-3qjq). Argo shows a ComparisonError; the running pods are
  untouched, you just can't sync until a fixed chart ships — immich-app/immich-charts#428. CI is held on Helm 4.3.2
  meanwhile. When the fixed chart lands: bump it, then lift the Helm hold in `renovate.json`.
- Forgot the admin password: `sudo k3s kubectl exec -n media deploy/immich-server -- immich-admin reset-admin-password`
- Changing `immich-db` also needs `ALTER USER immich WITH PASSWORD ...` in Postgres, or the server can't connect.
- `failed to create .../encoded-video`: NFS write permissions on `/data/images`.
- `ENOTFOUND database`: env vars must sit under `controllers.main.containers.main.env`, not top-level `env:`.
- `nodePort 30041 already allocated`: don't set a NodePort in the chart. The standalone `immich-server-local` Service owns it.
- Pods Pending: the worker lost its `immich-node` label.
