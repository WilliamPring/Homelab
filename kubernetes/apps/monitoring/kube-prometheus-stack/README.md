# Grafana stack

Metrics, logs, pod alerts. Three Argo apps: kube-prometheus-stack, loki, alloy.

**URL:** `https://grafana.williampring.ca` (Tailscale only)

**Secrets:** OpenBao `homelab/grafana` → `admin-user`, `admin-password`

**Alerts:** Alertmanager → bark-relay → Bark

## Setup
```bash
# Clean up old PVCs
kubectl -n monitoring delete pvc -l app.kubernetes.io/instance=kube-prometheus-stack

# Generate password
openssl rand -base64 24  # admin-password
```
1. Add both to OpenBao `homelab/grafana`
2. Replace `REPLACE_ME_DEVICE_KEY` in `bark-relay.yaml`
3. Apply ApplicationSet: `kubectl apply -f kubernetes/bootstrap/apps.yaml`
4. Sync: kube-prometheus-stack, then loki, then alloy

## Reset admin password
```bash
kubectl -n monitoring exec deploy/kube-prometheus-stack-grafana -c grafana -- grafana cli admin reset-admin-password '<new>'
```

## Key dashboards
- Homelab apps: CPU, RAM, restarts (RAM near limit = next OOMKill)
- App logs: pre-restart logs + K8s events
- Loki: `{namespace="apps", app="karakeep"} |= "error"`