# Grafana stack

Metrics, logs and pod alerts. Gatus checks whether a URL answers; this checks Kubernetes itself (crash loops, OOMKills, not-Ready pods). Keep both.

- URL: `https://grafana.williampring.ca` (Tailscale only)
- Manifests: `kubernetes/apps/monitoring/{kube-prometheus-stack,loki,alloy}/` (three Argo apps, charts pinned in each `kustomization.yaml`). All three auto-sync: merging a chart bump deploys it, so read its release notes first.
- Storage: local-path on the worker, not backed up. Prometheus 20Gi (15 days), Loki 10Gi (14 days), Grafana 2Gi, Alertmanager 1Gi.
- Secret: OpenBao `homelab/grafana` → `admin-user`, `admin-password`
- Alerts: Alertmanager → `bark-relay` (small Python translator, `bark-relay.py`) → Bark

## Setup
1. Delete leftover PVCs from old attempts. `sudo k3s kubectl -n monitoring get pvc` should show only `gatus-data` and `bark-data`.
2. Cloudflare DNS: `grafana` → master's Tailscale IP, grey cloud.
3. Save `admin-password` in OpenBao (`openssl rand -base64 24`). Grafana only reads it on **first** start; after that, change it in the UI.
4. Replace `REPLACE_ME_DEVICE_KEY` in `bark-relay.yaml` (same placeholder as Gatus and Argo; change all three together).
5. Re-apply the ApplicationSet once (kube-prometheus-stack needs `ServerSideApply=true`): `sudo k3s kubectl apply -f kubernetes/bootstrap/apps.yaml`
6. Sync in order: kube-prometheus-stack (takes a minute for the webhook cert), then loki, then alloy.
7. Test the alert path:
   ```bash
   sudo k3s kubectl -n monitoring run amtest --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
     curl -s -XPOST http://kube-prometheus-stack-alertmanager:9093/api/v2/alerts -H 'Content-Type: application/json' \
     -d '[{"labels":{"alertname":"TestAlert","namespace":"apps","severity":"warning"}}]'
   ```
   About a minute later you get 🔴 TestAlert, and 5 minutes after that a resolved message.

## Where to look
- Dashboards → Homelab apps: every app's CPU, RAM, restarts. **RAM % of limit near 100% = next OOMKill**; raise `limits.memory`.
- Dashboards → App logs: logs from before a restart, plus Kubernetes events (OOMKilling, BackOff).
- Explore → Loki: `{namespace="apps", app="wealthfolio"} |= "error"`
- Alerting → Silences: mute something for a while.
- To change the Homelab apps dashboard: edit in Grafana, Export → JSON over `dashboard-apps.json`, sync. UI-only edits get overwritten.

## What pages you
- Chart defaults: crash looping, not Ready, replica mismatch (15 min), stuck creating (1h), PVC or node disk filling.
- Homelab rules in `rules.yaml`: `ContainerOOMKilled`, `ContainerRestarting` (≥3 in 30 min).
- One push per alert name per namespace. Critical breaks through Focus. Re-pings every 12h. `info` alerts and `Watchdog` are never pushed.
- New rule: add it to `rules.yaml` and sync. Bad PromQL fails at sync time.

## Upgrades
Renovate bumps the three chart versions plus the Grafana, Loki and Alloy image tags in the values files. Prometheus and the operator ride with the chart; read release notes on major bumps (CRD changes).

## Gotchas
- Sync fails with `annotations: Too long`: ServerSideApply isn't on. Do step 5.
- Pods Pending: a leftover PVC on the master, or the worker is out of RAM.
- Login refused: `kubectl -n monitoring exec deploy/kube-prometheus-stack-grafana -c grafana -- grafana cli admin reset-admin-password '<new>'`
- Grafana OOMKilled: raise `grafana.resources` (now 1Gi limit). The App logs dashboard pulls 5000 lines every 30s.
- App logs empty: check `logs deploy/alloy` for push errors to `loki:3100`.
- Test alert never arrives: `logs deploy/bark-relay`. `pushed` = check the device key; nothing = Alertmanager never called.
