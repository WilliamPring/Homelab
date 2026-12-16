# Argo CD

Deploys every app from this repo. `https://deploy.williampring.ca` (Cloudflare tunnel → NPMplus, no Ingress).
Fallback: `http://192.168.68.63:30443` (NodePort, LAN only, plain HTTP).

- Install + config: `kubernetes/bootstrap/argocd/` (pinned upstream `install.yaml` + patches). Not self-managed.
- Apps: `kubernetes/bootstrap/apps.yaml`, an ApplicationSet. Every `kubernetes/apps/<ns>/<app>/` becomes app `<app>` in namespace `<ns>`.
- Notifications go to Bark (`argocd-notifications-cm.yaml`).

## Install / update
Re-run after any change in `kubernetes/bootstrap/argocd/`, including a Renovate bump of the install:
```bash
sudo k3s kubectl create namespace argocd          # first time only
sudo k3s kubectl apply -k kubernetes/bootstrap/argocd/ -n argocd
sudo k3s kubectl -n argocd rollout status deploy/argocd-server
sudo k3s kubectl apply -f kubernetes/bootstrap/apps.yaml   # first time, or after editing it
```
Use `-k`, not `-f`, for the argocd folder.

## Login
User `admin`. Initial password:
```bash
sudo k3s kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```
Then set your own (`argocd account update-password`, or patch `argocd-secret` with a bcrypt hash).

## Adding an app
`mkdir kubernetes/apps/<ns>/<app>/` + manifests, push, then click Sync. Never write an Application file.
- The push is the trigger. An unpushed commit = no app.
- Exactly two levels deep, or the glob `kubernetes/apps/*/*` ignores it silently.
- Skip the ~3 min poll: `sudo k3s kubectl annotate applicationset apps -n argocd argocd.argoproj.io/application-set-refresh=true --overwrite`
- Deleting a directory removes the Application but leaves its pods running. Clean up by hand.
- Hand edits to a generated Application get reverted. Change git or `templatePatch`.

## Sync mode: manual, except four apps
Auto-sync allow-list, in `apps.yaml` → `templatePatch`: `searxng`, `kavita`, `suwayomi`, `immich-public-proxy`.
They get `automated: {}` only: no `prune`, no `selfHeal`.

An app is ineligible if it has an `externalsecret.yaml` (the manual sync is your pause to add the key to OpenBao first),
a Helm chart (`appVersion` moves the image), or a data migration (immich, calibre). `bark` and `gatus` stay manual because they are the alerting.

To change the list: edit `templatePatch`, then `sudo k3s kubectl apply -f kubernetes/bootstrap/apps.yaml`.
The UI's "Enable Auto-Sync" toggle won't stick; the ApplicationSet overwrites it within a second.

## Gotchas
- `ERR_TOO_MANY_REDIRECTS`: `server.insecure` is off, or the tunnel points at `https://`. It must be `http://<node>:30443`. Test in incognito.
- NodePort patch must stay JSON-6902. A strategic-merge patch silently drops `nodePort`.
- After fixing a render error, use Hard Refresh (the render is cached).
- `must specify --enable-helm`: `argocd-cm` lacks the flag, or the repo-server wasn't restarted after the apply.
- Immich chart won't pull: Settings → Repositories → add it as Helm with OCI enabled.
- Namespace stuck OutOfSync: `kubectl label ns <ns> app.kubernetes.io/instance-`. Never Sync-with-Prune a shared namespace.
- Full error text: `make diag HOST=sysadmin@192.168.68.63` → `debug/argocd-diag.txt`.
