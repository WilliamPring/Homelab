# Grafana stack

Metrics, logs, pod alerts. Three Argo apps: kube-prometheus-stack, loki, alloy.

**URL:** `https://grafana.williampring.ca` (Tailscale only)

**Secrets:** OpenBao `homelab/grafana` → `admin-user`, `admin-password`

**Alerts:** Alertmanager → bark-relay → Bark (Bark group `alerts`, subtitle `Prometheus · <namespace> · <severity>`)

**Scraped beyond the chart's defaults:** Argo CD (`servicemonitors-argocd.yaml`), Gatus (`gatus/servicemonitor.yaml`),
cert-manager (`prometheus.servicemonitor` in its values), External Secrets (its values).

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
5. Then the apps whose ServiceMonitors need its CRD: gatus, cert-manager

## Reset admin password
```bash
kubectl -n monitoring exec deploy/kube-prometheus-stack-grafana -c grafana -- grafana cli admin reset-admin-password '<new>'
```

## Dashboards (folder: General, tag `homelab`)
| Dashboard | File | What for |
|---|---|---|
| **Homelab overview** (home page) | `dashboard-overview.json` | Anything down, firing, out of sync, not syncing from OpenBao, or about to expire; nodes; infra; Bark deliveries |
| Homelab apps | `dashboard-apps.json` | CPU, RAM, restarts per app (RAM near limit = next OOMKill), PVCs, ExternalSecrets |
| Uptime | `dashboard-uptime.json` | Gatus history: up/down timeline, uptime %, response time, edge cert days left |
| App logs | `dashboard-app-logs.json` | Logs from before a restart + Kubernetes events (Loki) |

`overview.json` is Grafana's home page through `grafana.ini` → `dashboards.default_home_dashboard_path` in `values.yaml`,
so keep that ConfigMap key name. To change any of them: edit in Grafana, then
"Export → JSON" over the file (git wins at the next Sync).

Loki example: `{namespace="apps", app="karakeep"} |= "error"`

## Alert rules (`rules.yaml`, on top of the chart's defaults)
| Alert | Fires when |
|---|---|
| ContainerOOMKilled | a container restarted because it ran out of memory |
| ContainerRestarting | 3+ restarts in 30 min, even if it recovers |
| ContainerMemoryNearLimit | above 90% of its memory limit for 15 min (before the OOMKill) |
| ContainerCannotStart | ImagePullBackOff / CreateContainerConfigError for 10 min (bad tag after a bump, missing secret key) |
| ExternalSecretNotSynced | an ExternalSecret not Ready for 15 min (a key missing in OpenBao, or OpenBao sealed) |
| CertificateExpiringSoon | a cert-manager cert under 14 days from expiry (renewal failing) |
| CertificateNotReady | a cert-manager cert not Ready for 30 min |

Uptime is NOT here: Gatus pages Bark itself. Argo sync/health events come from Argo Notifications.
Inhibition (`values.yaml` → `alertmanager.config.inhibit_rules`): ContainerCannotStart mutes KubeContainerWaiting and
KubePodNotReady for the same pod; ContainerOOMKilled mutes ContainerRestarting for the same container.

Test a rule change before pushing (promtool from a Prometheus release):
```bash
ruby -ryaml -e 'puts YAML.load_file("rules.yaml")["spec"].to_yaml' > /tmp/r.yaml && promtool check rules /tmp/r.yaml
```
