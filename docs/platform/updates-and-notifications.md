# Updates and notifications

Renovate opens PRs, you merge, Argo shows OutOfSync, Bark tells your phone, you click Sync. Nothing merges or deploys by itself.

## Renovate (`renovate.json`)
- Runs Monday before 9am (Vancouver). Security fixes any time, label `security`.
- Waits 3 days after a release (`minimumReleaseAge`).
- No automerge. Stateless patch/digest bumps (homepage, searxng, degoog, busybox) come as one grouped PR, label `low-risk`.
- immich, kavita, calibre get label `⚠️ db-migration`: read the notes, back up, then merge.
- Changes under `kubernetes/bootstrap/argocd/` get label `argocd`: merge, then re-apply Argo by hand.
- Only pinned versions are visible. `:latest` or `"*"` = no PRs.
- PR missing? Check the "Renovate Dependency Dashboard" issue on GitHub.

## Argo → Bark (`kubernetes/bootstrap/argocd/argocd-notifications-cm.yaml`)
Every app is subscribed. Triggers: `on-out-of-sync` (update waiting), `on-deployed`, `on-sync-failed`, `on-health-degraded`.
Tapping a push opens `https://deploy.williampring.ca`.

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
- Gatus: outages (`docs/apps/gatus.md`).
- Alertmanager: pod alerts via `bark-relay` (`docs/apps/grafana.md`).
- Bark is the only channel. If Bark is down, nothing can tell you.

## Proxmox → Bark
Catches things below the cluster. Datacenter → Notifications → Add → Webhook:
- URL `http://192.168.68.62:30889/push`, POST, header `Content-Type: application/json`
- Secret `device_key` = your Bark key (keep it out of the body)
- Body:
  ```json
  {"device_key": "{{ secrets.device_key }}", "title": "Proxmox: {{ escape title }}",
   "body": "{{ escape message }}", "level": "active", "group": "proxmox"}
  ```
Make a second target with `"level": "timeSensitive"`, and route warning/error to it with a matcher.
Test it: `pvesh create /cluster/notifications/endpoints/webhook/bark-proxmox/test`.

Proxmox does not alert when a VM stops. For master-down, use a cron on the host (every 5 min) that pings `192.168.68.63`
and curls Bark once, using a stamp file in `/run` so it doesn't repeat every run.

## Not automated (on purpose)
- k3s upgrades.
- A second alert channel.
