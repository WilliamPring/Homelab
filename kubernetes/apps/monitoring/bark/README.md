# Bark

iOS push notifications via Apple APNs. Only alert channel (Gatus, Argo, Alertmanager via bark-relay).

**URLs:** `https://bark.williampring.ca` (via NPMplus) · in-cluster `bark.monitoring.svc.cluster.local:8080`

**Device keys:** Inline in manifests (see below). Reinstalling Bark app generates new key — update everywhere.

## Who sends what
Bark threads pushes by `group`, one per sender, each with its own icon:

| group | Sender | Sends | Level |
|---|---|---|---|
| `gatus` | Gatus | a check failed 3× / recovered 2× | timeSensitive |
| `alerts` | Alertmanager → bark-relay | Prometheus alerts (OOM, restarts, memory near limit, can't start, secrets, certs, node/disk defaults) | critical → timeSensitive, warning → active, resolved → passive |
| `argocd` | Argo CD Notifications | update waiting (manual apps), deployed, sync failed, degraded, can't render | failures timeSensitive, rest active |
| `proxmox` | Proxmox webhook | host events (`docs/platform/updates-and-notifications.md`) | active / timeSensitive |

## Device key locations
- `kubernetes/apps/monitoring/gatus/deployment.yaml` → `BARK_DEVICE_KEY`
- `kubernetes/bootstrap/argocd/argocd-notifications-cm.yaml` → `barkDeviceKey`
- `kubernetes/apps/monitoring/kube-prometheus-stack/bark-relay.yaml` → `BARK_DEVICE_KEY`
- Proxmox → Datacenter → Notifications → webhook secret `device_key` (not in git)
- Proxmox `/root/.bark-key` (not in git)
- `kubernetes/apps/media/navidrome/audit-cronjob.yaml` → `BARK_DEVICE_KEY` (weekly music audit summary)

## Test push
```bash
curl -X POST http://<node>:30889/push \
  -H 'Content-Type: application/json' \
  -d '{"device_key":"<KEY>","title":"homelab","body":"hello"}'
```