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
- `platform/opentofu-openbao.md`: OpenBao's mounts, policies, auth methods and ESO role as code (never secret values).

## Apps
- Media: `apps/immich.md`, `apps/kavita.md`, `apps/calibre.md`, `apps/suwayomi.md`, `apps/navidrome.md`, `apps/kindle.md`, `apps/qbittorrent.md`, `apps/arr-stack.md` (Prowlarr, Sonarr, Radarr, Bazarr), `apps/jellyfin.md`, `apps/seerr.md`
- Tools: `apps/searxng.md`, `apps/degoog.md`, `apps/karakeep.md`, `apps/actual.md`, `apps/wealthfolio.md`, `apps/homepage.md`
- Monitoring: `apps/gatus.md`, `apps/bark.md`, `apps/grafana.md` (Prometheus, Loki, Alloy, Alertmanager)

## Runbooks
- `runbooks/rebuild-from-zero.md`: the whole stack from a blank cluster, in order.
- `runbooks/cheatsheet.md`: everyday commands.
- `runbooks/cluster-cleanup.md`: removing an app and what it left behind.
- `runbooks/cloudflare-access-argocd.md`: Cloudflare Access (email code) in front of the public Argo CD.
- `platform/opentofu-proxmox.md`: the Proxmox VMs and LXCs as code (adopted one at a time).
- `runbooks/proxmox-install.md`, `runbooks/couchdb-lxc-setup.md`, `runbooks/tailscale-mullvad-exit-node.md`

## Architecture
- `architecture/production-architecture.md`: how this compares to production, and what to learn next.
- `architecture/platform-decisions.md`: why things are the way they are.

## Archive
- `archive/`: retired apps and the old SOPS setup.

## Known gaps
- No automated backups for NFS data or the Immich database.
- Bark is the only alert channel.
- The Immich Ingress still lives in Ansible's `tls_ingress` role.
- `deploy.williampring.ca` is public. Cloudflare Access (email code) and Argo's login are in front of it; `bark.` has no Access.
- k3s isn't pinned (Ansible installs `stable`).
