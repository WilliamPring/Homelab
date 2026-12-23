# Lab: onboard a throwaway app

Take `traefik/whoami` from a directory in git to a URL on your phone, then remove it. About 45 minutes.
After this, use `docs/platform/adding-an-app.md` as the checklist.

## Before you start
```bash
brew install kubectl helm kubeconform yamllint pre-commit
make hooks
```
You need SSH to the master (`ssh sysadmin@192.168.68.63`), the Argo UI, Cloudflare and Tailscale on your test device.
If `make conventions` fails with `invalid multibyte character`, run `export LANG=en_US.UTF-8`.

## 1. Write the directory
```bash
cp -r kubernetes/templates/app kubernetes/apps/apps/whoami
cd kubernetes/apps/apps/whoami && rm storage.yaml README.md
```
`kustomization.yaml`:
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources: [deployment.yaml, service.yaml, ingress.yaml]
```
`deployment.yaml`:
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: { name: whoami, namespace: apps, labels: { app: whoami } }
spec:
  replicas: 1
  selector: { matchLabels: { app: whoami } }
  template:
    metadata: { labels: { app: whoami } }
    spec:
      securityContext: { runAsNonRoot: true, runAsUser: 65534 }
      containers:
        - name: whoami
          image: traefik/whoami:v1.12.0      # pinned
          args: ["--port=8080"]
          ports: [{ name: http, containerPort: 8080 }]
          readinessProbe: { httpGet: { path: /health, port: http } }
          resources: { requests: { cpu: 10m, memory: 16Mi }, limits: { memory: 64Mi } }
```
`service.yaml`:
```yaml
apiVersion: v1
kind: Service
metadata: { name: whoami, namespace: apps, labels: { app: whoami } }
spec:
  selector: { app: whoami }
  ports: [{ name: http, port: 80, targetPort: http }]
```
`ingress.yaml`:
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: whoami
  namespace: apps
  labels: { app: whoami }
  annotations: { cert-manager.io/cluster-issuer: letsencrypt }
spec:
  ingressClassName: traefik
  tls: [{ hosts: [whoami.williampring.ca], secretName: whoami-tls }]
  rules:
    - host: whoami.williampring.ca
      http:
        paths:
          - path: /
            pathType: Prefix
            backend: { service: { name: whoami, port: { number: 80 } } }
```

## 2. Check before pushing
```bash
make render APP=kubernetes/apps/apps/whoami   # 3 objects
make conventions && make lint && make validate
```
Try breaking it, then undo each change:
- `:latest` tag → conventions check C fails.
- Files one level too shallow → check A fails. Argo would just ignore them silently.
- Remove the readiness probe → check G warns.
- Service selector typo → nothing catches it. You'd see "no available server" later.

## 3. DNS
Cloudflare: `A whoami` → the master's Tailscale IP, grey cloud (orange can't reach a Tailscale IP). `dig +short whoami.williampring.ca` → `100.x`.

## 4. Push and sync
```bash
git add kubernetes/apps/apps/whoami && git commit -m "feat(whoami): lab app" && git push
sudo k3s kubectl -n argocd get applications whoami      # OutOfSync / Missing, within ~3 min
```
Argo UI → whoami → read the diff → Sync. Then watch:
```bash
sudo k3s kubectl get pods -n apps -l app=whoami -w                              # 0/1 then 1/1
sudo k3s kubectl get endpointslices -n apps -l kubernetes.io/service-name=whoami
sudo k3s kubectl get certificate -n apps whoami-tls                             # True in 1-2 min
curl https://whoami.williampring.ca                                             # from a Tailscale device
```
Bark should push "update waiting", then "deployed".

## 5. Wire it in (real apps only)
- Homepage tile: `kubernetes/apps/apps/homepage/config/services.yaml`.
- Gatus: one `apps` endpoint (in-cluster URL) and one `edge` endpoint (hostname + cert expiry) in `kubernetes/apps/monitoring/gatus/configmap.yaml`.
- Doc: `<app>/README.md` (same shape as `kubernetes/apps/apps/wealthfolio/README.md`) and a line in `docs/index.md`.

## 6. Tear it down
```bash
git rm -r kubernetes/apps/apps/whoami && git commit -m "chore(whoami): remove lab app" && git push
sudo k3s kubectl delete deploy,svc,ingress -n apps -l app=whoami
sudo k3s kubectl delete secret whoami-tls -n apps
```
Removing the directory doesn't delete the pod or the DNS record; you clean up both yourself.

## Real apps: what changes
- Precious data: NFS PV on .50 (`Retain`), folder owned 1000:1000, container runs as uid 1000. Copy `apps/actual/storage.yaml`.
- Rebuildable data: local-path PVC + `strategy: Recreate`. SQLite never goes on NFS.
- Secrets: `bao kv put homelab/<app> …` before syncing, plus `externalsecret.yaml`. Restart the pod after a change.
- DB: one Postgres role per app on .7 (`scripts/postgres-app-setup.sh`), one Valkey user on .103.
- Heavy app: `nodeSelector: immich-node: "true"`.
- LAN access: `type: NodePort` with a free port from the README.

## Probes
- Look at the image's own `HEALTHCHECK` first (`docker inspect` → `Config.Healthcheck`).
- No health endpoint: probe `/` (a redirect counts as a pass).
- The app checks the `Host` header (Homepage): add `httpHeaders`, or the probe gets a 400.
- Sidecars need probes too. One unready container takes the whole pod out of its Service.
- Readiness first. Add liveness only if a restart fixes the hang. Slow migrations: use a `startupProbe`.

## When it doesn't work
Work outside in: Argo → pod → Ready → endpoints → Ingress/cert/DNS.
- App not in Argo: not pushed, or the directory is at the wrong depth.
- `ComparisonError`: run `make render`, fix it, then Hard Refresh.
- `ExternalSecret` `SecretSyncedError`: a key is missing in OpenBao.
- `Pending`: PVC not bound, `nodeSelector` matches no node, or not enough memory.
- `CreateContainerConfigError`: Secret or key missing.
- `CrashLoopBackOff`: `kubectl logs deploy/<app> -n <ns> --previous`.
- `0/1 Running`: readiness failing. Check `describe pod`.
- `permission denied` under `/data`: folder not owned by 1000, or the container isn't uid 1000.
- Traefik 404: no Ingress for that host. `no available server`: the Service has no Ready endpoints.
- Cert warning: `kubectl describe challenge -A` (`docs/platform/tls.md`).
