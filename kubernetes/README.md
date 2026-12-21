# kubernetes/ — everything Argo CD deploys

```
kubernetes/
├── bootstrap/
│   ├── argocd/            Argo CD itself: pinned upstream install + patches (build flags, RBAC,
│   │                      notifications, the LAN NodePort).  Applied by hand:  sudo k3s kubectl apply -k kubernetes/bootstrap/argocd/ -n argocd
│   └── apps.yaml          the ApplicationSet: every kubernetes/apps/<namespace>/<app>/ → one Application (applied once)
├── apps/
│   └── <namespace>/<app>/ the app. Directory name = Argo app name. Parent dir = Kubernetes namespace.
└── templates/app/         copyable skeleton for a new app (ignored by the ApplicationSet, rendered by CI)
```

| Namespace | Apps |
|---|---|
| `media` | immich, immich-prereqs, immich-public-proxy, kavita, calibre, suwayomi, navidrome, qbittorrent, jellyfin, seerr, sonarr, radarr, prowlarr, bazarr |
| `apps` | searxng, degoog, homepage, karakeep, actual, wealthfolio |
| `monitoring` | gatus, bark, kube-prometheus-stack, loki, alloy |
| `cert-manager` | cert-manager, cert-manager-issuer |

Every app directory has a `kustomization.yaml` — raw manifests and Helm charts (`helmCharts:`) alike. Sync is
MANUAL everywhere: Argo shows the diff, you click.

- **Add / change / remove an app:** `docs/platform/adding-an-app.md` — first time? `docs/learn/onboarding-an-app.md`
- **How Argo renders and applies:** `docs/platform/argocd.md`
- **The whole flow:** `docs/index.md` · conventions: `../CLAUDE.md`
