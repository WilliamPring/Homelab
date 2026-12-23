# Gatus

Uptime checks that page through [Bark](bark.md) after 3 failures in a row, and again when the service recovers. `https://status.williampring.ca` · LAN `http://192.168.68.62:30881`

- Manifests: `kubernetes/apps/monitoring/gatus/`. All checks are in `configmap.yaml` (groups: apps, edge, infra, dns).
- Bark key: `BARK_DEVICE_KEY` in `deployment.yaml`, inline on purpose
- New app: add its in-cluster URL to `apps` and its hostname to `edge`.

## Gotchas
- Gatus reads config only at start. After syncing a ConfigMap change: `sudo k3s kubectl -n monitoring rollout restart deploy/gatus`
- Edge all red, apps green: pods can't reach the master's Tailscale IP. Point the edge checks at `https://traefik.kube-system.svc.cluster.local` with a `Host` header instead.
- Suwayomi's check expects `401` on purpose (Basic auth).
- The "Bark (push server)" check is dashboard-only, since nothing can page about Bark being down.
- No pushes: check the device key, then the gatus logs.
