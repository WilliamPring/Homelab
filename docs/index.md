# Docs

Two Proxmox hosts → a k3s cluster (master .63, worker .62) built by Ansible → every app deployed from this repo by Argo CD.
Rules: `../CLAUDE.md`. Ports and hostnames: `../README.md`. Common kubectl: `runbooks/cheatsheet.md` → Everyday kubectl.

## Learn
- `learn/onboarding-an-app.md`: lab that walks a throwaway app in and back out. Start here.
- `../ansible/LEARN.md`: Ansible, using this repo.

## Platform
- `platform/adding-an-app.md`: checklist for a new app.
- `platform/argocd.md`: install, login, ApplicationSet, the auto-sync allow-list.
- `platform/openbao.md`: secrets. To add one, see Add or change a secret.
- `platform/tls.md`: cert-manager + Let's Encrypt over Cloudflare DNS-01.
- `platform/updates-and-notifications.md`: Renovate, plus Argo/Proxmox → Bark.
- `platform/ci.md`: GitHub Actions checks and `make check`.
- `platform/redis.md`: shared Valkey on .103, one ACL user per app.
- `platform/opentofu.md`: Cloudflare as code (Access apps, wildcard DNS), state in R2, applied by hand.
- `opentofu/openbao/README.md`: OpenBao's mounts, policies, auth methods and ESO role as code.

## Apps (each app directory has a README.md)
- Media: `kubernetes/apps/media/immich/`, `kubernetes/apps/media/kavita/`, `kubernetes/apps/media/calibre/`, `kubernetes/apps/media/suwayomi/`, `kubernetes/apps/media/navidrome/`, `kubernetes/apps/media/qbittorrent/`, `kubernetes/apps/media/jellyfin/`, `kubernetes/apps/media/seerr/`
- *arr stack: `apps/arr-stack.md` (Prowlarr, Sonarr, Radarr, Lidarr, Bazarr workflow)
- Tools: `kubernetes/apps/apps/searxng/`, `kubernetes/apps/apps/degoog/`, `kubernetes/apps/apps/karakeep/`, `kubernetes/apps/apps/actual/`, `kubernetes/apps/apps/wealthfolio/`, `kubernetes/apps/apps/homepage/`
- Monitoring: `kubernetes/apps/monitoring/gatus/`, `kubernetes/apps/monitoring/bark/`, `kubernetes/apps/monitoring/kube-prometheus-stack/` (Prometheus, Loki, Alloy, Alertmanager)
- Kindle/KOReader setup: `runbooks/kindle-koreader.md`

## Runbooks
- `runbooks/rebuild-from-zero.md`: the whole stack from a blank cluster, in order.
- `runbooks/immich-db-lxc.md`: Immich's Postgres on its own LXC (OpenTofu): build, migrate from the in-cluster one, roll back, upgrade.
- `runbooks/cheatsheet.md`: everyday commands.
- `runbooks/cluster-cleanup.md`: removing an app and what it left behind.
- `runbooks/cloudflare-access-argocd.md`: Cloudflare Access (email code) in front of the public Argo CD.
- `runbooks/crs310-switch.md`: CRS310 basement switch — Phase A mgmt bring-up (done), bench test / move / cleanup pending, open items listed.
- `platform/opentofu-proxmox.md`: the Proxmox VMs and LXCs as code (adopted one at a time).
- `runbooks/proxmox-install.md`, `runbooks/couchdb-lxc-setup.md`, `runbooks/tailscale-mullvad-exit-node.md`, `runbooks/kindle-koreader.md`

## Architecture
- `architecture/production-architecture.md`: how this compares to production, and what to learn next.
- `architecture/platform-decisions.md`: why things are the way they are.
- `architecture/improvement-plan.md`: ranked improvement backlog (review of 2026-12-27), incl. moving Immich's Postgres to an LXC.

## Archive
- `archive/`: retired apps and the old SOPS setup.

## Known gaps
The full ranked list, with fixes: `architecture/improvement-plan.md`.
- No automated backups for NFS data or the Immich database.
- Bark is the only alert channel.
- The Immich Ingress still lives in Ansible's `tls_ingress` role.
- `deploy.williampring.ca` is public. Cloudflare Access (email code) and Argo's login are in front of it; `bark.` has no Access.
- k3s isn't pinned (Ansible installs `stable`).
