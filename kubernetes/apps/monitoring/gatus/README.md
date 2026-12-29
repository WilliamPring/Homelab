# Gatus

Uptime checks. Pages via Bark after 3 failures. All checks in `configmap.yaml` (groups: apps, edge, infra, dns).

**URLs:** `https://status.williampring.ca` · LAN `http://192.168.68.62:30881`

**Bark key:** `BARK_DEVICE_KEY` in `deployment.yaml` (inline)

**Who watches Gatus:** Healthchecks.io. The `Gatus heartbeat` check pings it every 2 min (URL from OpenBao
`homelab/healthchecks` → `gatus-ping-url`, `externalsecret.yaml`), and it emails when that stops.
Setup: `kube-prometheus-stack/README.md` → Dead man's switch.

## Add check
Add in-cluster URL to `apps` group, hostname to `edge` group in `configmap.yaml`.
Every app with an Ingress has both. The *arrs' `/ping` (Bazarr: `/api/system/ping`) answer without a login.

## Push format (Bark)
- Title `🔴 DOWN <check>` / `🟢 UP <check>`, subtitle `Gatus · <group>`.
- Body: the conditions with ❌/✅ and the error (e.g. `connection refused`), empty on a resolve.
- Bark group `gatus`, Gatus icon, tap opens `https://status.williampring.ca`.
- Level is `timeSensitive` for both: the custom provider can only vary `[ALERT_TRIGGERED_OR_RESOLVED]`.

## Metrics
`metrics: true` serves `/metrics`; `servicemonitor.yaml` has Prometheus scrape it. Grafana → **Uptime** shows the
history (timeline, uptime %, response times, cert days left), and the Overview counts failing checks.
Prometheus has no rules on these on purpose: Gatus already pages, so one outage stays one push.

## After config change
```bash
kubectl -n monitoring rollout restart deploy/gatus
```