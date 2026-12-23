# Homepage

The dashboard. Every app with a UI gets a tile. Two health checks per tile: `siteMonitor` (HTTP to Service) + `podSelector` (pod status).

**URL:** `https://home.williampring.ca`

**Config:** `config/` → ConfigMap via `configMapGenerator`. Auto-sync enabled.

**Secrets:** OpenBao `homelab/homepage` → widget API keys (`HOMEPAGE_VAR_*`, all optional). Must all exist for ESO to write the Secret.

## Add tile
Edit `config/services.yaml`:
```yaml
- Thing:
    href: https://thing.williampring.ca
    description: what it does
    icon: thing.png
    siteMonitor: http://thing.<ns>.svc.cluster.local:<port>/health
    namespace: <ns>
    podSelector: app=thing
```

## Widget secrets
`{{HOMEPAGE_VAR_X}}` → env var `HOMEPAGE_VAR_X`. Add to OpenBao `homelab/homepage`, `externalsecret.yaml`, `deployment.yaml`.

## LAN fallback
Use NodePorts on `192.168.68.63` when DNS/Tailscale are down. Bookmarks at bottom of page.

## Argo token
Generate: `argocd account generate-token --account homepage` (account in `kubernetes/bootstrap/argocd/`)