# Gatus

Uptime checks. Pages via Bark after 3 failures. All checks in `configmap.yaml` (groups: apps, edge, infra, dns).

**URLs:** `https://status.williampring.ca` · LAN `http://192.168.68.62:30881`

**Bark key:** `BARK_DEVICE_KEY` in `deployment.yaml` (inline)

## Add check
Add in-cluster URL to `apps` group, hostname to `edge` group in `configmap.yaml`.

## After config change
```bash
kubectl -n monitoring rollout restart deploy/gatus
```