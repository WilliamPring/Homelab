# Immich — self-hosted photos (iPhone sync)

Self-hosted photo/video backup for your iPhone. This is the goal the homelab was built
for: your camera roll syncs to your own server, photos stored on the TrueNAS NAS.

> **Dec 2026: the photo library moves from the old file server (`192.168.68.50:/data/images`) to
> TrueNAS (`192.168.68.106:/mnt/tank/photos/immich`).** Steps: `docs/runbooks/nas-migration-immich.md`.
> NAS layout + uid table: `docs/platform/nas.md`.

---

## Architecture (how it fits your setup)
```
iPhone / browser
   │
   ├─ LOCAL:   http://<node-ip>:30041            (NodePort, plain http — no CF/cert)
   └─ REMOTE:  https://immich.williampring.ca     (Ingress + Tailscale + LE cert)
        │
        ▼
   immich-server  (k3s pod, pinned to the 32GB worker)
        ├─ Postgres (VECTOR image, local disk on worker) ← metadata + face/search embeddings
        ├─ Valkey (Redis)                                ← job queue
        └─ machine-learning pod                          ← CLIP / face detection
        │
        ▼
   Photo library → NFS: 192.168.68.106:/mnt/tank/photos/immich   ← the actual photos (TrueNAS)
```
- **Postgres** is a *special* image (`ghcr.io/immich-app/postgres:…-vectorchord…`) — Immich needs the vector extension; vanilla Postgres won't work. It stays on **local disk** (never NFS).
- **Library** (the photos) lives on the **TrueNAS NAS** (`192.168.68.106:/mnt/tank/photos/immich`, dataset `tank/photos/immich`).
- Everything is **pinned to the 32GB worker** (label `immich-node=true`).

---

## Deployment (GitOps — Argo CD)

Immich is deployed by **Argo CD**, split into **two Applications** (mirrors the prereqs +
chart split, and lets Postgres sync before Immich):

| Argo Application | Source | What it deploys |
|---|---|---|
| `immich-prereqs` | `kubernetes/apps/media/immich-prereqs/` (raw manifests) | vector Postgres (Deployment/PVC/Service) + NFS library PV/PVC |
| `immich` | OCI chart `ghcr.io/immich-app/immich-charts` + `kubernetes/apps/media/immich/values.yaml` | immich-server, machine-learning, valkey |

**Chart/version:** the chart is pinned in `kustomization.yaml` (`helmCharts:` → `version:`; Renovate's
kustomize manager bumps it). The **Immich version is pinned separately** in `values.yaml` at
`controllers.main.containers.main.image.tag` (currently **v3.3.5**). That top-level `controllers`
block is shared, so the one tag pins both `immich-server` and `immich-machine-learning`. Without
the pin you get the chart's default appVersion, which changes whenever the chart bumps (chart
0.13.4 → v3.2.0). Renovate tracks the tag through a custom regex manager (`renovate.json` →
"Immich APP version") and opens one `⚠️ db-migration` PR per release. ⚠️ The key is NOT
top-level `image.tag` — that is silently ignored by this chart.

### What stays OUT of git (must already exist)
| Item | How | Check |
|---|---|---|
| `immich-db` Secret (Postgres password) | hand/Ansible-managed | `kubectl get secret immich-db -n media` |
| node label `immich-node=true` | `kubectl label node k3s-worker-01 immich-node=true` | `kubectl get node k3s-worker-01 --show-labels \| grep immich-node` |
| Ingress `immich.williampring.ca` | still in Ansible `tls_ingress` (deferred) | `kubectl get ingress -n media` |

### Deploy / sync (order matters — prereqs FIRST)
```bash
# after git push, and confirming the secret + node label exist:
# push → the ApplicationSet registers `immich-prereqs` within ~3 min → Argo UI → immich-prereqs → review → SYNC
# push → the ApplicationSet registers `immich` within ~3 min → Argo UI → immich → review → SYNC
```
- Sync is **MANUAL** — Argo shows OutOfSync and waits for you to click Sync.
- **OCI gotcha:** if the `immich` app errors that OCI isn't enabled, register it once —
  UI → Settings → Repositories → Connect repo → type Helm, URL
  `ghcr.io/immich-app/immich-charts`, **Enable OCI ✓**.
- ⚠️ Keep sync manual (no `automated:` block) — a chart/version bump runs a **DB migration**;
  snapshot the worker before any Sync that changes the version.

### Upgrading Immich (e.g. 3.0.0 → 3.1.0)
1. **Read the release notes** for every version you're crossing
   (https://github.com/immich-app/immich/releases) — check for breaking changes / manual steps.
   3.1.0 has none that affect this setup (only "drop support for iOS 14" on mobile).
2. **Snapshot the worker** (Proxmox) and **`pg_dump`** the DB:
   ```bash
   sudo k3s kubectl exec -n media deploy/immich-postgres -- \
     pg_dumpall --clean --if-exists --username=immich | gzip > immich-db-$(date +%F).sql.gz
   ```
3. Bump `controllers.main.containers.main.image.tag` in `kubernetes/apps/media/immich/values.yaml` → git push.
   (Usually Renovate has already opened that PR — merging it is this step.)
4. Argo UI → `immich` app → Refresh → **review the diff** (expect: both Deployments' image tag
   change, plus any chart-version drift since the last sync) → **Sync**.
5. Watch the migration + startup:
   ```bash
   sudo k3s kubectl get pods -n media -w
   sudo k3s kubectl logs -n media deploy/immich-server -f      # look for "Migrations" then "Immich Server is listening"
   ```
   Then in the web UI: **Administration → Server Status** shows the new version; run a quick
   upload + search to confirm ML/DB are healthy.

The migration is one-way; the snapshot/dump is your rollback. (Downgrades are NOT supported
once a migration has run.) The Postgres image (`16-vectorchord0.4.3`) needs no change for 3.x —
upstream's own compose still ships VectorChord 0.4.3.

---

## Accessing Immich

### 1. LOCAL — NodePort (simplest, NO Cloudflare / DNS / cert) ⭐
Immich works over plain **http** on any node's IP. If the service isn't a NodePort yet:
```bash
sudo k3s kubectl patch svc immich-server -n media -p \
'{"spec":{"type":"NodePort","ports":[{"name":"http","port":2283,"targetPort":2283,"nodePort":30041}]}}'
sudo k3s kubectl get svc immich-server -n media    # TYPE=NodePort, 2283:30041
```
Then, on the **same LAN**:
```
http://192.168.68.62:30041      (worker — where Immich runs)
http://192.168.68.63:30041      (master — also works; k8s routes it)
```
- Browser: create the admin account here on first run.
- iPhone app (same WiFi): Server URL = `http://192.168.68.62:30041`.
- ⚠️ NodePort set via `patch` reverts on the next `helm upgrade` — to make it permanent, bake it into the chart values or a standalone Service.

### 2. LOCAL — hostname with the real cert, NO Cloudflare (/etc/hosts)
Reach it by hostname on the LAN (real HTTPS) without any Cloudflare DNS. Traefik on the
node's `:443` routes by hostname:
```bash
# /etc/hosts on your Mac/Arch:
192.168.68.63   immich.williampring.ca      # any node's LAN IP (master shown; worker .62 works too)
```
```
https://immich.williampring.ca   🔒
```
Requires the `immich` Ingress deployed + `immich-tls` cert issued (`kubectl get certificate -n media`).
On the iPhone you'd need a matching per-device DNS entry (or use the NodePort URL instead).

### 3. REMOTE — domain + Cloudflare + Tailscale (works anywhere, incl. cellular)
```
Cloudflare DNS:  immich → A → <MASTER's Tailscale 100.x IP>   (grey cloud / DNS only)
Device:          Tailscale ON
Browse:          https://immich.williampring.ca
iPhone app:      Server URL https://immich.williampring.ca
```
- Use the **master's** Tailscale IP (consistent with vault/search — Traefik routes by hostname, so one IP serves all).
- Needs `immich-tls` issued (cert-manager via Cloudflare DNS-01).

---

## Passwords & accounts

Immich has **two separate passwords** — don't confuse them:
```
1. Your ADMIN LOGIN   → the account you sign into the app/web UI with
2. The DATABASE password → how immich-server + immich-postgres talk to each other
```

### 1. Admin login (the app account)
- **Create the admin account in the BROWSER** (web UI) — the first-run setup screen only appears there.
- The **mobile app is login-only** (no "create" button) — log in with the web-created account.
- Then in the app: **Settings → Backup → enable**.

**Forgot it? Reset via the CLI (on the server):**
```bash
# reset the admin password (prints a fresh temporary one):
sudo k3s kubectl exec -n media deploy/immich-server -- immich-admin reset-admin-password
# list users (find the admin email):
sudo k3s kubectl exec -n media deploy/immich-server -- immich-admin list-users
```
⚠️ The pod must be **Running** to exec in. If it's stuck (NFS mount / missing label), fix that
first — see the Troubleshooting table.

### 2. Database password (the `immich-db` secret)
This is **out of git** (hand/Ansible-managed) — the vector Postgres and immich-server both read it.
```bash
# view the current DB password:
sudo k3s kubectl get secret immich-db -n media -o jsonpath='{.data.password}' | base64 -d; echo

# (re)create it — e.g. after a cluster rebuild where the secret was lost:
sudo k3s kubectl create secret generic immich-db -n media \
  --from-literal=password='<YOUR_DB_PASSWORD>' \
  --dry-run=client -o yaml | sudo k3s kubectl apply -f -
```
⚠️ **Both `immich-server` and `immich-postgres` reference this secret** — if you *change* it,
you must also reset it inside Postgres (`ALTER USER immich WITH PASSWORD ...`) or they'll
mismatch and the server can't connect. On a fresh DB, just set both to the same value.

> 🔑 Recurring gotcha: `immich-db` (this secret) + the `immich-node=true` node label are
> **not in git**. A rebuilt/restored worker comes up without them → Postgres won't start or
> pods stay `Pending`. Recreate the secret (above) + re-label the node:
> `sudo k3s kubectl label node k3s-worker-01 immich-node=true --overwrite`

---

## Storage
```
Library (photos) → NFS 192.168.68.106:/mnt/tank/photos/immich   (RWX, TrueNAS)
Postgres (DB)    → local disk on the worker                      (NEVER on NFS)
```
- **TrueNAS share** `/mnt/tank/photos/immich`: Hosts = the two k3s nodes; **Maproot User/Group = root**
  while Immich runs as root (the old export's `no_root_squash`). Files are owned `immich:homelab`
  (2101:2000), mode 750/640. Setup and why: `docs/platform/nas.md`.
- `spec.nfs` of the PV is **immutable** — moving it again means scale to 0 → delete PVC + PV → sync
  (`docs/runbooks/nas-migration-immich.md`, phase 2).
- Snapshots: `photos` hourly 2d / daily 30d / weekly 6mo on TrueNAS — that's the undo for a deleted photo.

---

## Troubleshooting (issues hit during setup)
| Symptom | Cause / fix |
|---------|-------------|
| `getaddrinfo ENOTFOUND database` | DB env in the wrong place → must be under `controllers.main.containers.main.env` in the values (not top-level `env:`) |
| `failed to create <UPLOAD_LOCATION>/encoded-video` | NFS write perms → the TrueNAS share lacks **Maproot root** (Immich runs as root and gets squashed to `nobody`) |
| startup error about a missing `.immich` file | a folder was copied without its hidden marker → re-run the rsync from the runbook (`-a` copies dotfiles) |
| Helm: `nodePort 30041 already allocated` | a single NodePort leaks onto the ML service — don't set it in `service.main`; use a scoped patch/standalone Service |
| Can't hit it locally (ClusterIP) | no node port → add a NodePort (method 1) or use the Ingress |
| "site cannot be reached" on the domain | DNS not resolving (no CF record) or Tailscale off — `dig +short immich.williampring.ca` |
| App: "wrong username", no create option | create the admin in the **web UI** first; the app only logs in |
| Pod Pending | worker not labeled — `kubectl get node <worker> --show-labels` should have `immich-node=true` |

### Handy checks
```bash
sudo k3s kubectl get pods -n media -o wide     # all Running, on the worker?
sudo k3s kubectl get pv,pvc -n media           # immich-library PVC → Bound
sudo k3s kubectl logs -n media -l app.kubernetes.io/name=immich-server -f
```

---

## Quick reference
```
Local (no CF):   http://192.168.68.62:30041           (NodePort, plain http, same LAN)
Local (cert):    /etc/hosts → node LAN IP → https://immich.williampring.ca
Remote:          https://immich.williampring.ca       (Cloudflare + Tailscale)
Admin reset:     kubectl exec … immich-admin reset-admin-password
Photos land in:  192.168.68.106:/mnt/tank/photos/immich   (TrueNAS)
```
