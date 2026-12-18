# Homepage

The dashboard. `https://home.williampring.ca`. Every app with a UI gets a tile.

- Manifests: `kubernetes/apps/apps/homepage/`, namespace `apps`. No storage. On the auto-sync allow-list: merging deploys, so add any new OpenBao key before merging.
- Config: one file per Homepage config in `config/` (`settings`, `services`, `widgets`, `bookmarks`, `kubernetes`, `custom.css`), turned into a ConfigMap by `configMapGenerator`.
- Secret: OpenBao `homelab/homepage` → widget API keys (all `optional: true`, so the pod starts without them)
- RBAC: read-only ClusterRole `homepage` (get/list on namespaces, pods, nodes, ingresses, metrics) in `rbac.yaml`.

## Reading a tile
Each tile has two health checks, and both skip Cloudflare, Tailscale, Traefik and the cert:
- `siteMonitor`: HTTP probe of the in-cluster Service, from the pod.
- `podSelector`: the pod's status, from the Kubernetes API.

| Tile | Link | Means |
|---|---|---|
| green | works | all fine |
| green | dead | app fine, edge broken (DNS, Tailscale, Traefik, cert). Check Gatus. |
| red | pod Running | app up but not answering HTTP |
| red | pod down | app down. Check logs. |

## Adding a tile
```yaml
- Thing:
    href: https://thing.williampring.ca
    description: what it does
    icon: thing.png
    siteMonitor: http://thing.<ns>.svc.cluster.local:<port>/health
    namespace: <ns>
    podSelector: app=thing
```
Also add the app to Gatus (Gatus checks the edge, Homepage checks in-cluster). Immich and Argo CD have `podSelector` commented out: their labels aren't verified, and a wrong one shows red for a healthy app.

## Widget secrets
`{{HOMEPAGE_VAR_X}}` in the config is replaced by env var `HOMEPAGE_VAR_X`. Chain: OpenBao → `externalsecret.yaml` → `deployment.yaml` env → config.

| Key | Where to get it |
|---|---|
| `HOMEPAGE_VAR_IMMICH_KEY` | Immich → Account Settings → API Keys, `server.statistics` only |
| `HOMEPAGE_VAR_QBITTORRENT_KEY` | qBittorrent → Options → WebUI → API Key |
| `HOMEPAGE_VAR_KAVITA_KEY` | Kavita → Settings → Account → API Key |
| `HOMEPAGE_VAR_CALIBRE_USERNAME` / `_PASSWORD` | a low-privilege Calibre-Web user |
| `HOMEPAGE_VAR_SUWAYOMI_USERNAME` / `_PASSWORD` | the login in `suwayomi/deployment.yaml` |
| `HOMEPAGE_VAR_KARAKEEP_KEY` | Karakeep → User Settings → API Keys |
| `HOMEPAGE_VAR_ARGOCD_KEY` | token for the read-only `homepage` account (below) |

All nine keys must exist or ESO writes nothing. Use `unset` as a placeholder. After changing one: force-sync the ExternalSecret, then `rollout restart deploy/homepage`.

Argo token: the `homepage` account is in `kubernetes/bootstrap/argocd/` (`argocd-cm-patch.yaml`, `argocd-rbac-cm.yaml`). Argo doesn't sync bootstrap files, so:
```bash
kubectl apply -k kubernetes/bootstrap/argocd -n argocd
argocd account generate-token --account homepage
```

New widget: add the `widget:` block with the in-cluster URL, then the key in OpenBao, `externalsecret.yaml` and `deployment.yaml` (`optional: true`). `make conventions` checks they match.

## LAN fallback
Bookmarks at the bottom of every tab use NodePorts on `192.168.68.63` (master). Every node serves every NodePort, so `.62` works too. Use them when tiles are dead but pods are fine.

Keep these outside the cluster too. Homepage has no NodePort, so if DNS dies you can't load the page:
```
Argo CD  http://192.168.68.63:30443
Gatus    http://192.168.68.63:30881
Bark     http://192.168.68.63:30889
```
`deploy.`, `bark.` and `pulse.williampring.ca` go through NPMplus + Cloudflare, not Traefik. Alerts go to Bark in-cluster on purpose, so a Cloudflare outage can't silence them.

## Glances on Proxmox (not done yet)
The two Proxmox widgets at the end of `widgets.yaml` are commented out until Glances runs on each host (`.96`, `.89`):
```bash
apt install -y glances   # version must match `version:` in widgets.yaml (3.x on PVE 8, 4.x on PVE 9)
```
Run it as a systemd service with `ExecStart=/usr/bin/glances -w --disable-webui --bind <host-ip>`. No auth by default, so bind to the LAN IP only.

## Gotchas
- Every link in the fallback list dies at once but pods look fine: a node IP changed (the master used to be `.93`). Set DHCP reservations and check `kubectl get nodes -o wide`.
- `400 Host validation failed`: add the host (with port) to `HOMEPAGE_ALLOWED_HOSTS`. The probe uses `127.0.0.1:3000`, which is always allowed.
- Config edit did nothing: the ConfigMap name has a hash so pods roll on sync. Never set `disableNameSuffixHash`. Sync with Prune to clear old ones.
- Header back on one row after an upgrade: `custom.css` targets Homepage's internal class names. Fix it there.
- Cluster widgets empty: `kubectl top nodes` must work (metrics-server).
- Node tile shows `-`: its Prometheus query returned nothing. Run it in Grafana Explore.
- Removing the app leaves the ClusterRole and ClusterRoleBinding behind. Delete them by name.
- Service discovery (`ingress`, `traefik`, `gateway`) is off on purpose, so `services.yaml` is the only source of tiles.
