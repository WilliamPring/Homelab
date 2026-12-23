# Adding an app

Checklist. Copy `kubernetes/templates/app/` (or `kubernetes/apps/apps/wealthfolio/`). First time? Do `docs/learn/onboarding-an-app.md`.

## Decide first
- Namespace: `media`, `apps` or `monitoring`. The path is `kubernetes/apps/<ns>/<app>/`.
- State: NFS on .50 (precious), local-path (rebuildable), Postgres .7 / Valkey .103 (one role/user per app).
- Access: hostname `<app>.williampring.ca` (Tailscale), plus a free NodePort from the README if LAN devices need it. Never public.
- Secrets: none, or `externalsecret.yaml` reading OpenBao `homelab/<app>`.

## Files
- `deployment.yaml`: pinned image tag, requests + memory limit, a readiness probe on every container (sidecars too), uid 1000 for NFS, `strategy: Recreate` with an RWO volume, `nodeSelector: immich-node: "true"` if heavy.
- `service.yaml`, `ingress.yaml` (Traefik + `cert-manager.io/cluster-issuer: letsencrypt`), `storage.yaml` (NFS PV `Retain` + PVC by `volumeName`, or local-path PVC).
- `kustomization.yaml` lists them all, `externalsecret.yaml` included.
- Helm chart: use `helmCharts:` with a pinned `version`. If the chart sets the app version, pin `image.tag` in `values.yaml` and add a Renovate custom manager (see `media/immich`).

## Check locally
`make validate && make conventions && make lint`, and `make render APP=kubernetes/apps/<ns>/<app>` to eyeball the output.

## Outside the cluster (before Sync)
- Cloudflare DNS: `<app>` → master's Tailscale IP, grey cloud. Once the OpenTofu wildcard `*` record is applied (`docs/platform/opentofu.md`), new apps need no record: `dig +short <app>.williampring.ca` should already show the `100.x`.
- NFS: `mkdir -p /data/<folder> && chown -R 1000:1000 /data/<folder>` on 192.168.68.50.
- DB: `sh scripts/postgres-app-setup.sh <app> [extra_db ...]` on the Postgres LXC (extra DBs for apps that want two, like the *arrs' `<app>_log`). Valkey ACL user: `docs/platform/redis.md`.
- Secrets: `bao kv put homelab/<app> KEY=…` before the first Sync. ESO writes nothing until every key exists.

## Push and sync
Push → app appears in Argo (~3 min) → read the diff → Sync. Check pods are Ready and `kubectl get certificate -n <ns> <app>-tls` is True.

## Ships with
- `make validate` and `make lint` green.
- `<app>/README.md` (same shape as `kubernetes/apps/apps/wealthfolio/README.md`) and a line in `docs/index.md`.
- Homepage tile: `kubernetes/apps/apps/homepage/config/services.yaml`.
- Gatus endpoint: `kubernetes/apps/monitoring/gatus/configmap.yaml`.
- Renovate can see the pin. Stateless apps go in the `stateless patch updates` group, migrating apps in `db-migration`.
- A new NodePort goes in the README table.

## Removing an app
Delete the directory and push. Then delete the live resources, DNS record, Homepage tile, Gatus endpoint and doc by hand. NFS and DB data stay until you delete them (`docs/runbooks/cluster-cleanup.md`).
