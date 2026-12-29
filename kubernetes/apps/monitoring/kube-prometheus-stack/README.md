# Grafana stack

Metrics, logs, pod alerts. Three Argo apps: kube-prometheus-stack, loki, alloy.

**URL:** `https://grafana.williampring.ca` (Tailscale only)

**Secrets:** OpenBao `homelab/grafana` → `admin-user`, `admin-password` · `homelab/healthchecks` → `watchdog-ping-url`
(Alertmanager only, its own Secret) and `gatus-ping-url` (read by `gatus`)

**Alerts:** Alertmanager → bark-relay → Bark (Bark group `alerts`, subtitle `Prometheus · <namespace> · <severity>`)

**Dead man's switch:** Alertmanager's always-firing `Watchdog` → Healthchecks.io every ~2 min. Healthchecks.io, outside
the homelab, alerts by email when the pings stop. Setup and test below.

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

## Dead man's switch (Healthchecks.io)
Everything that alerts runs in the cluster: Prometheus, Alertmanager, bark-relay, Bark, Gatus. If the worker, the
cluster, the power or the internet goes, the phone stays quiet. So two heartbeats leave the homelab for
[Healthchecks.io](https://healthchecks.io) (free Hobbyist plan), which alerts when they **stop**:

| Check | Pinged by | Stops when |
|---|---|---|
| `homelab-alertmanager` | Alertmanager, the `Watchdog` alert every ~2 min (`values.yaml` → route `healthchecks`) | Prometheus or Alertmanager is down or broken, the worker, the cluster, power or internet |
| `homelab-gatus` | Gatus, the `Gatus heartbeat` check every 2 min (`gatus/configmap.yaml`) | Gatus is down, its node, the cluster, power or internet |

The alert channel is set in Healthchecks.io (email by default). It must not be Bark, which runs in the cluster.

**Setup (once, BEFORE merging: `kube-prometheus-stack` auto-syncs, and its Alertmanager can't start without the Secret):**
1. healthchecks.io → sign up → create the two checks: **Period 5 minutes, Grace 5 minutes** each.
   Integrations: email (on by default), or another channel outside the homelab.
2. Copy each check's ping URL (`https://hc-ping.com/<uuid>`) into OpenBao, through stdin, so it lands in neither a
   command line nor the shell history:
   ```bash
   read -rsp 'homelab-alertmanager ping URL: ' u && printf %s "$u" | bao kv put homelab/healthchecks watchdog-ping-url=-
   read -rsp 'homelab-gatus ping URL: ' u && printf %s "$u" | bao kv patch homelab/healthchecks gatus-ping-url=-; unset u
   bao kv get homelab/healthchecks      # both keys listed
   ```
3. Merge. `kube-prometheus-stack` syncs by itself. **Sync `gatus`** by hand (manual-sync).

**Check it works:**
```bash
kubectl -n monitoring get externalsecret alertmanager-healthchecks gatus-healthchecks   # both Ready
kubectl -n monitoring logs alertmanager-kube-prometheus-stack-alertmanager-0 -c alertmanager | grep -i -E "healthchecks|error"   # nothing
```
Both checks turn green in Healthchecks.io within a few minutes, and the *Gatus heartbeat* row is green in Gatus.
To test the alert itself, pause a check in Healthchecks.io, or scale Gatus to 0 for 10 min and wait for the email.

**Planned maintenance** (shutting the cluster down): pause both checks in Healthchecks.io first, or expect the email.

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
