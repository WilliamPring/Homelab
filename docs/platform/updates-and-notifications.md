# Updates and notifications

Two paths:
- **Auto-deploy apps** (the Argo auto-sync allow-list, see [argocd](argocd.md), minus wealthfolio and suwayomi): Renovate merges non-major bumps itself, Argo deploys, Bark tells you it happened.
- **wealthfolio, suwayomi**: auto-sync but no automerge. You review the PR; merging deploys.
- **Everything else**: Renovate opens PRs, you merge, Argo shows OutOfSync, Bark tells your phone, you click Sync.

## Renovate (`renovate.json`)
- Runs Monday before 9am Eastern (`America/Toronto`, so EST in winter and EDT in summer). Security fixes any time, label `security`.
- Waits 3 days after a release (`minimumReleaseAge`).
- Automerge only for the auto-sync allow-list (minus two), and never for majors. The rule, in order:
  1. The file is in an allow-listed app's directory, and the app is not wealthfolio (no backup, DB migrations) or
     suwayomi (preview builds). The rule is by file, so busybox automerges in degoog but not in qbittorrent.
  2. The update is minor, patch, digest or pin. Majors get a normal PR with `⚠️ major`.
  3. It is at least 3 days old, and CI (`validate`) is green. Red or pending CI = no merge; the PR waits for you.
  Automerged PRs carry label `automerge`, so the PR history shows what went in without you.
- Stateless patch/digest bumps come grouped: `auto-deploy stateless patch updates` (homepage, searxng, degoog; automerges)
  and `stateless patch updates` (gatus, qbittorrent's busybox; label `low-risk`, you merge). They are split because a
  group automerges only if every update in it may.
- immich, kavita, calibre, wealthfolio get label `⚠️ db-migration`. immich/calibre/wealthfolio: read the notes, back up, then merge.
  kavita automerges, so for it the label is a heads-up after the fact.
- Changes under `kubernetes/bootstrap/argocd/` get label `argocd`: merge, then re-apply Argo by hand.
- Only pinned versions are visible. `:latest` or `"*"` = no PRs.
- PR missing? Check the "Renovate Dependency Dashboard" issue on GitHub.

## Argo → Bark (`kubernetes/bootstrap/argocd/argocd-notifications-cm.yaml`)
Every app is subscribed. Triggers:
- `on-out-of-sync`: update waiting. **Manual apps only**: an auto-sync app deploys by itself, and `on-deployed` says so.
- `on-deployed`, `on-sync-failed`, `on-health-degraded`.
- `on-sync-status-unknown`: Argo can't render or compare the app (kustomize/helm error, repo unreachable).

Pushes go to Bark group `argocd` with the app's namespace as subtitle. Tapping one opens `https://deploy.williampring.ca`
(Cloudflare Access code once per session, then Argo).

After changing the ConfigMap:
```bash
sudo k3s kubectl apply -k kubernetes/bootstrap/argocd/ -n argocd
sudo k3s kubectl -n argocd rollout restart deploy/argocd-notifications-controller
```
Test it:
```bash
sudo k3s kubectl -n argocd exec deploy/argocd-notifications-controller -- \
  argocd-notifications template notify app-deployed kavita --recipient bark
```
Nothing arrives? `kubectl -n argocd logs deploy/argocd-notifications-controller`. Template errors show at startup.

## Other senders
- Gatus: outages (`kubernetes/apps/monitoring/gatus/README.md`).
- Alertmanager: pod, secret and cert alerts via `bark-relay` (`kubernetes/apps/monitoring/kube-prometheus-stack/README.md`).
- Bark is the only push channel. Healthchecks.io, outside the homelab, emails when Alertmanager or Gatus stop
  sending their heartbeats (the cluster, a node, power or internet down): `kube-prometheus-stack/README.md` →
  Dead man's switch.
- Which sender uses which Bark group and level: `kubernetes/apps/monitoring/bark/README.md` → "Who sends what".
- Grafana → Homelab overview → "Failed pushes 24h" counts Alertmanager and Argo deliveries that Bark refused.

## Proxmox → Bark
Catches things below the cluster. Datacenter → Notifications → Add → Webhook:
- URL `http://192.168.68.62:30889/push`, POST, header `Content-Type: application/json`
- Secret `device_key` = your Bark key (keep it out of the body)
- Body:
  ```json
  {"device_key": "{{ secrets.device_key }}", "title": "Proxmox: {{ escape title }}",
   "body": "{{ escape message }}", "level": "active", "group": "proxmox",
   "icon": "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/proxmox.png"}
  ```
Make a second target with `"level": "timeSensitive"`, and route warning/error to it with a matcher.
Test it: `pvesh create /cluster/notifications/endpoints/webhook/bark-proxmox/test`.

Proxmox does not alert when a VM stops. For master-down, use a cron on the host (every 5 min) that pings `192.168.68.63`
and curls Bark once, using a stamp file in `/run` so it doesn't repeat every run.

## Not automated (on purpose)
- k3s upgrades.
- A second alert channel.
