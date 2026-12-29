# Improvement plan

A ranked backlog from a full repo review on 2026-12-27, against `main` at `75babd3` (after PR #124).
It is a snapshot: **re-check an item against current `main` before starting it.** Tick items off below
and link the PR that closed each one.

Ranked by *(chance of losing data or failing silently × impact) ÷ effort*. Items 1–7 are where the
setup is actually brittle. Items 8–23 harden it. The nits are at the end.

## Checklist

**Tier 1: data, and "would I even know?"**
- [ ] 1. Backups: vzdump of VMs and LXCs to TrueNAS, `pg_dump` on .7, Wealthfolio, off-site copy, one test restore
- [ ] 2. Bark device key: `REPLACE_ME` gets re-applied by Argo
- [x] 3. External dead-man's switch (Healthchecks.io for Alertmanager + Gatus). Not done: the alert path off the worker,
  dropped because the master is the fuller node since the Immich DB move
- [ ] 4. Argo `on-health-degraded` fires about once per app (bug)
- [ ] 5. Navidrome reads a different path from the one Lidarr imports into (bug)
- [ ] 6. Karakeep: automerged with no backup; pin `DB_WAL_MODE=false`
- [ ] 7. Worker memory: Immich Postgres is BestEffort; reservations, PriorityClasses, rebalance

**Tier 2: de-brittling the ecosystem and the *arr stack**
- [ ] 8. Restore the deleted runbook gotchas, and fix ~50 dangling `docs/apps/*.md` links
- [ ] 9. One group (3001) and setgid across `tank/media`
- [ ] 10. Lidarr parity, plus CI checks that encode the CLAUDE.md rules
- [ ] 11. Explicit node placement for every local-path app
- [ ] 12. Pin k3s, upgrade through git, datastore snapshots
- [ ] 13. Last hand-made secrets into OpenBao; Immich Ingress into Argo
- [ ] 14. *arr health checks beyond `/ping`
- [ ] 15. Recyclarr (TRaSH profiles as code)
- [ ] 16. Infrastructure endpoints as Services; one NFS volume definition; explicit mount options
- [ ] 17. NetworkPolicies
- [ ] 18. Argo AppProject + sync retry; Actions pinned by SHA
- [ ] 19. Close Bark's public route
- [ ] 20. Monitor what's outside the cluster (LXC disks, ZFS, SMART)
- [ ] 21. Pod Security warn mode, service-account tokens, securityContext
- [ ] 22. Local split-horizon DNS on a Pi
- [ ] 23. Optional *arr extras

**Worked plans**
- [ ] Appendix A: move Immich's Postgres off the cluster to its own LXC (closes most of 1 and 7 for Immich). PRs #126 + #127 (draft), runbook `docs/runbooks/immich-db-lxc.md`

---

## Tier 1: data, and "would I even know?"

### 1. Backups
**Problem.** `docs/index.md` → Known gaps says it already: no automated backups.
- Wealthfolio's SQLite is on local-path. `wealthfolio/storage.yaml` says "nothing backs it up".
- Immich's Postgres is on a local-path PVC.
- Every *arr and Seerr database lives only on the Postgres LXC (.7). Servarr's built-in backup **skips the
  database when it is on Postgres**, so `pg_dump` is the only backup of all *arr state.
- Jellyfin users, Navidrome playlists and Suwayomi's H2 database are also on node disks.

**Fix.**
- A nightly Proxmox vzdump of both k3s VMs and the LXCs (.7, .91, .103) to an NFS datastore on TrueNAS.
  This one step covers every local-path PVC, because they live on the VM disks.
- A nightly `pg_dumpall` cron on .7, written to TrueNAS, keeping 14.
- Confirm Immich's built-in nightly database dump lands in `tank/photos/immich/backups`.
- A `sqlite3 .backup` CronJob for Wealthfolio, written to NFS.
- TrueNAS periodic snapshots of `tank/photos`, `tank/media/library` and `tank/data`, plus an off-site copy
  (Cloud Sync to B2 or R2) of photos, database dumps and Actual/Karakeep.
- One practice restore: Wealthfolio, and the Immich database into a scratch namespace. Write it up in
  `docs/runbooks/`.

### 2. Bark device key: `REPLACE_ME` gets re-applied by Argo
**Problem.** `REPLACE_ME_DEVICE_KEY` is in `kube-prometheus-stack/bark-relay.yaml`, `gatus/deployment.yaml`
and `bootstrap/argocd/argocd-notifications-cm.yaml`.
- bark-relay belongs to kube-prometheus-stack, which auto-syncs **and** is automerged. If the key was patched
  live, the next Renovate merge re-applies the Deployment and Alertmanager pushes stop without any error.
- Every manual Gatus sync reverts Gatus's copy the same way.

Keeping the key inline is the owner's choice (`docs/platform/openbao.md` → Known debt). This is the concrete
failure mode that comes with it.

**Fix.**
- Put the key in OpenBao at `homelab/bark`.
- Read it through ExternalSecrets for Gatus and bark-relay.
- For Argo, use `argocd-notifications-secret`, also through an ExternalSecret in `argocd`, and reference it
  as `$bark-device-key`.

### 3. External dead-man's switch, and the alert path off the worker
**Problem.**
- `kube-prometheus-stack/values.yaml` routes `Watchdog` to the `null` receiver.
- Gatus, Bark, Alertmanager and bark-relay all run in the cluster, mostly on the worker. If the worker, the
  cluster or the power dies, the phone stays quiet. The Gatus config already warns that this "looks like a
  quiet week".

**Fix.**
- Route `Watchdog` to an external heartbeat: healthchecks.io (free), or a Gatus or Uptime Kuma on a Pi.
  That service alerts by email or a separate push path when the heartbeat stops.
- Pin Alertmanager, bark-relay, Bark and Gatus to the master, so the alert path doesn't share a node with
  Immich and Jellyfin.

**Done (Dec 2026):** the Healthchecks.io heartbeats, `kube-prometheus-stack/README.md` → Dead man's switch. The
move to the master is dropped: since the Immich database left the worker, the master is the fuller node, and
the heartbeat now reports a dead worker anyway.

### 4. Bug: Argo `on-health-degraded` fires about once per app
**Problem.** `argocd-notifications-cm.yaml` sets `oncePer: app.status.health.status` on that trigger.
- The notifications engine never clears a oncePer key when the condition turns false
  (`pkg/controller/state.go`: `if result.OncePer != "" { return false }`).
- The value is always `Degraded`, so the first outage pushes and every later one is silent, until the
  annotation history drops the old key.

**Fix.** Delete that one line. Argo's built-in version of this trigger has no `oncePer`. To check an app's
state: `kubectl -n argocd get app <name> -o jsonpath='{.metadata.annotations.notified\.notifications\.argoproj\.io}'`.

### 5. Bug: Navidrome never sees what Lidarr imports
**Problem.**
- `navidrome/storage.yaml` mounts `/mnt/tank/media/music`.
- Lidarr's root folder is `/data/library/music`, which is `tank/media/library/music`
  (`docs/apps/arr-stack.md` → Wiring).
- Navidrome's own `deployment.yaml` header even says `library/music`.

**Fix.**
- Create a new volume pair pointing at `library/music`. A volume's NFS path can't be changed in place, so
  do it the way qbittorrent did (`qbittorrent/storage.yaml` header).
- Move the existing music into the TRaSH layout.

### 6. Karakeep: automerged with no backup
**Problem.**
- Wealthfolio is kept out of automerge for "DB migrations, no backup". Karakeep has the same profile: SQLite
  on NFS with no backups, and migrations run on start. It **is** in the automerge list in `renovate.json`.
- Upstream says `DB_WAL_MODE` "will become the default", and must not be used on a network drive. Karakeep's
  database is on NFS.

**Fix.**
- Set `DB_WAL_MODE=false` explicitly.
- Take Karakeep out of automerge until item 1 is in place.
- After item 1, consider putting Karakeep and Wealthfolio back in.

### 7. Worker memory
**Problem.**
- `immich-prereqs/postgres.yaml` gives Postgres no resource requests or limits. That makes it BestEffort,
  the first pod Kubernetes evicts when memory runs short.
- The worker's memory limits add up to about 31 GiB before counting Postgres:
  - Immich server and machine learning: 8 Gi each (the shared `controllers.main` block gives both 8 Gi).
  - Jellyfin and Suwayomi: 4 Gi each.
  - qBittorrent: 2 Gi, plus Gluetun.
  - Prometheus: 2 Gi.
  - Grafana and Loki: 1 Gi each.
  - Alloy and the smaller monitoring pieces make up the rest.
- That VM sits on a 32 GB host, and `KubeMemoryOvercommit` is disabled.

**Fix.**
- Give Postgres requests and limits plus a liveness probe, or move it out entirely (Appendix A).
- Add k3s memory reservations for the system and Kubernetes itself, plus eviction thresholds, in Ansible.
- Add PriorityClasses:
  - Critical: databases and the alert path.
  - Low: qBittorrent, FlareSolverr, Jellyfin.
- Give machine learning its own memory limit.
- Move the monitoring stack to the master.

## Tier 2: de-brittling the ecosystem and the *arr stack

### 8. Restore the deleted runbook knowledge
**Problem.**
- Commit `a5eac7f` ("compress docs") removed about 260 lines that matter during an outage:
  - qBittorrent's kill-switch test and leak checks.
  - The `Init:1/2`, stale ip-rule, `tun`, `Unauthorized` and DNS-blocklist gotchas.
  - The Gatus gotchas.
- About 50 references to `docs/apps/<app>.md` point at nothing; only `arr-stack.md` still exists.
- Those docs commits went straight to `main` without CI.

**Fix.**
- Restore the Gotchas and Verify sections from `a5eac7f^`.
- Repoint the links to `kubernetes/apps/<ns>/<app>/README.md`.
- Send docs changes through PRs too.

### 9. One group across the shared media dataset
**Problem.** Apps write to `tank/media` as different users and groups:
- The *arrs, qBittorrent and Jellyfin: `2103:3001`.
- Kavita, Calibre and Suwayomi: `1000:1000`.
- Navidrome: `2102:2000`, and group 2000 is dead.

Every new app becomes a permissions puzzle.

**Fix.**
- Put every app in group 3001 (`PGID` or `supplementalGroups`) with `UMASK 002`.
- Run `chmod g+s` on the directories, or use an inheriting TrueNAS ACL, so new files keep group 3001.
- Remove the stale "chown 1000:1000 on .50" instructions from the storage files.

### 10. Lidarr parity, and CI checks that encode the CLAUDE.md rules
**Problem.**
- Lidarr has no Homepage tile; it's the only Ingress without one.
- Its tag `3.1.6` isn't the fixed `-lsNNN` form the other *arrs use.
- It's missing from both the *arr versioning rule and the `db-migration` label rule in `renovate.json`.

**Fix.**
- Fix the three gaps above.
- Add checks to `scripts/ci/check-conventions.sh`:
  - The automerge list in `renovate.json` must be a subset of the auto-sync allow-list in
    `bootstrap/apps.yaml`. Today that rule is only enforced by memory.
  - Every Ingress host must have a Gatus endpoint and a Homepage tile.
  - Repo-relative doc paths must resolve.

### 11. Explicit node placement
**Problem.** A local-path volume pins its pod to whichever node it first landed on. The *arrs, Seerr, Bark,
Gatus and Homepage have no `nodeSelector`, so where they run is decided by history, not by git.

**Fix.**
- Add role labels through Ansible and set nodeSelectors to match.
- Rename `immich-node`: it now carries monitoring, Jellyfin and qBittorrent too.

### 12. Pin k3s and upgrade it through git
**Problem.** `ansible/group_vars/all.yml` installs the `stable` channel. A rebuild, or a newly joined worker,
can come up on a newer version than the master, which isn't supported.

**Fix.**
- Pin `INSTALL_K3S_VERSION` with a `# renovate:` comment so upgrades arrive as PRs.
- Upgrade through system-upgrade-controller, synced manually.
- Consider `--cluster-init` so k3s takes scheduled snapshots of its datastore.

### 13. Finish "one owner per thing"
**Problem.** The `immich-db` Secret is created by Ansible, and `cloudflare-api-token` was made by hand. The
Immich Ingress still lives in Ansible's `tls_ingress` role.

**Fix.**
- Move both secrets into OpenBao and read them with ExternalSecrets. That leaves `openbao-approle` as the
  only bootstrap secret.
- Move the Ingress into `kubernetes/apps/media/immich` and delete the role.

### 14. *arr health beyond `/ping`
**Problem.** `/ping` only proves the process is up. The real failures are an indexer going down, the
download client becoming unreachable, a root folder going missing, or imports failing.

**Fix, either of:**
- exportarr sidecars with an alert on `*_system_health_issues`.
- Gatus checks on `/api/v3/health` (`/api/v1/health` for Prowlarr and Lidarr), passing the API key that's
  already in OpenBao through an environment variable. Start these dashboard-only until they're quiet.

### 15. Recyclarr
**Problem.** The fiddliest *arr configuration — quality profiles and custom formats — exists only in the
*arr databases.

**Fix.** Run Recyclarr as a CronJob. It keeps TRaSH profiles and custom formats as YAML in git and syncs them
into Sonarr and Radarr. They become reviewable, and recoverable if a database is lost.

### 16. Give infrastructure addresses one name each
**Problem.** `.106` appears 17 times and `.7` 11 times. Moving Postgres or TrueNAS means editing about 10
files, and a new volume name each time.

**Fix.**
- Selector-less Services, such as `postgres.infra.svc` and `valkey.infra.svc`. ⚠️ Argo CD 3 excludes
  `EndpointSlice`/`Endpoints` by default (`resource.exclusions`). Remove them from the exclusions in
  `argocd-cm-patch.yaml` first, or Argo silently skips the slices; Appendix A used IPs for that reason.
- A shared kustomize component for the `tank/media` volume.
- Explicit NFS mount options: `nfsvers=4.2,hard,noatime`.
- A "TrueNAS maintenance: scale the media apps to 0 first" runbook, because hard mounts leave processes
  hung otherwise.

### 17. NetworkPolicies
**Problem.** k3s enforces NetworkPolicies, and there are none. Any pod can reach:
- FlareSolverr, which fetches any URL for whoever asks.
- The Alertmanager API, which can silence every alert.
- Argo, Prometheus and qBittorrent.

SearXNG, degoog and Homepage deploy without anyone reviewing the update.

**Fix.**
- Default-deny incoming traffic in `media` and `apps`.
- Allow Traefik (kube-system) and the monitoring namespace.
- Allow the app pairs that need to talk:
  - Prowlarr ↔ the *arrs
  - the *arrs → qBittorrent
  - Seerr → the *arrs and Jellyfin
  - Bazarr → the *arrs
  - Prowlarr → FlareSolverr

### 18. Supply chain
**Problem.** Automerge plus auto-sync means nobody looks at an update before it runs.

**Fix.**
- Replace `project: default` in `bootstrap/apps.yaml` with an AppProject limited to this repo and the chart
  repos.
- Add `retry` to automated sync. Today a failed auto-sync waits for the next commit.
- Pin GitHub Actions by SHA (`helpers:pinGitHubActionDigests`); `render-diff` has write access to pull
  requests.

### 19. Close Bark's public route
**Problem.** `bark.` goes through the tunnel with no Cloudflare Access in front. The phone only needs it once,
to register.

**Fix.** Remove the route after registering, or put Access or basic auth in front of it.

### 20. Monitor what's outside the cluster
**Problem.** Gatus only checks that the LXCs and TrueNAS answer on a port. Nothing watches disk space on .7,
.50 or .91, ZFS pool health, or SMART. A full disk on .7 takes down six apps at once.

**Fix.**
- Run node_exporter on the LXCs and Proxmox hosts, and scrape them with a `ScrapeConfig`.
- Route TrueNAS's own alerts to the phone.

### 21. Pod Security warn mode, tokens, securityContext
**Fix.**
- Label the namespaces `pod-security.kubernetes.io/warn`. This is item 3 in
  `production-architecture.md` → Next to learn.
- Set `automountServiceAccountToken: false` everywhere except Homepage.
- Use `drop: [ALL]` and `allowPrivilegeEscalation: false` where the image allows it. The LinuxServer images
  need root at startup, so expect warnings from those.

### 22. Local split-horizon DNS
**Problem.** Every hostname depends on Cloudflare's public DNS and on Tailscale. When either is down,
hostnames fail even at home, and you're left with the plain-HTTP NodePorts.

**Fix.** Run AdGuard or Unbound on a Pi, answering `*.williampring.ca → 192.168.68.63` on the LAN. HTTPS
hostnames then work at home either way.

### 23. Optional *arr extras
- **VPN port forwarding:** Mullvad doesn't offer it, so qBittorrent isn't connectable. That only matters for
  private trackers.
- **qbit_manage:** cleans up orphaned and unregistered torrents.
- **Byparr:** a drop-in replacement if FlareSolverr keeps failing Cloudflare challenges.
- **Jellyfin hardware transcoding:** pass the iGPU through so Jellyfin stops competing with Immich for CPU.
- **Unpackerr:** only if your trackers ship .rar releases.

## Nits

| Where | Issue |
|---|---|
| `kubernetes/README.md` | Says "MANUAL everywhere"; the table is missing lidarr, flaresolverr and external-secrets |
| `docs/index.md` | Links `platform/opentofu-proxmox.md`, which doesn't exist |
| `docs/architecture/production-architecture.md` | Says CI is "not required to merge"; four checks are required |
| Kavita, Calibre, Suwayomi storage; `immich-prereqs/library.yaml`; `jellyfin/README.md` | Still say the data is on the .50 file server; it's on .106 now |
| `navidrome/storage.yaml` | Owner `2001:2000`, but group 2000 is dead |
| `immich-prereqs/postgres.yaml` header | "keep the old PG14 PVC for rollback" is stale |
| `ExternalSecretNotSynced` | Defined in both `external-secrets/rules.yaml` and `kube-prometheus-stack/rules.yaml` |
| `gatus/deployment.yaml` | `checksum/config: "see-argocd-diff"` is a fixed string that does nothing; use configMapGenerator like bark-relay |
| Image tags | `busybox:1.38`, `jellyfin:12.4`, `lidarr:3.1.6` and `kavita:version-…` can move under you; consider digest pinning for the apps whose upgrades run database migrations |
| Immich Postgres image | Renovate can't read `16-vectorchord…` tags (moot after Appendix A) |
| `scripts/ci/validate.sh` | Sections 2–3 are dead code; the header mentions `gitops/`; `render-all.sh` still strips `generators:`; the `validate.yaml` header says "secrets encrypted" |
| kubeconform | No `-kubernetes-version`; the CRD catalog is fetched from an unpinned `main` |
| `cert-manager-issuer/letsencrypt.yaml` | The ACME email is a work address in a public repo; use a personal alias |
| `ai/readme.md` | Unrelated local-LLM notes in a public infrastructure repo |
| `jellyfin/deployment.yaml` | `/cache` has a 10Gi `sizeLimit`; going over it evicts the pod mid-stream |
| Kavita | Mounts Calibre's PVC, so pruning Calibre breaks Kavita |
| Ansible | `host_key_checking=False`; hard-coded `k3s-worker-01`; stale "single-node" inventory comment; unpinned `curl \| sh`; no OS patching role; no ansible-lint |
| `scripts/postgres-app-setup.sh` | Passes the password on the `psql` command line, where `ps` and the server log can see it |
| GitHub settings | `delete_branch_on_merge` is off (about 30 stale branches); `enforce_admins` is false |

---

## Appendix A: move Immich's Postgres off the cluster

### Where it should live

| Option | Verdict |
|---|---|
| Stay in k3s on local-path | Workable only with backups and resource limits. It still dies with the worker VM, ties the database to k3s rebuilds, and competes for the worker's RAM. |
| In k3s on NFS from TrueNAS | **No.** Immich's requirements page says the database "should ideally use local SSD storage, and never a network share of any kind". |
| The shared Postgres LXC (.7) | **No.** It's Alpine, with no VectorChord packages. Immich expects superuser. Every *arr would be tied to Immich's Postgres and extension upgrades. |
| A VM or app on TrueNAS | **No.** It turns the NAS into a compute host whose upgrades carry the database. TrueNAS's app layer has already changed once (k3s apps → Docker in 24.10). A pool of HDDs is a poor fit for Postgres, and it would be managed outside git. Its one real advantage: it's the same failure domain as the photo library. |
| **A dedicated LXC on Proxmox** | **Yes.** It matches the existing pattern (.7, .103, .91). It runs on local NVMe, gets backed up by vzdump, frees worker RAM, and survives a k3s rebuild. Immich documents this as "Pre-existing Postgres". |
| Later: iSCSI from TrueNAS (democratic-csi) | The systemic fix if every local-path volume should leave the node disks. More moving parts, so not now. |

TrueNAS's job in this design is to **hold the backups**, not to run the database.

**Which Proxmox host.** On the worker's host, nothing changes about what Immich depends on. On the other host
it works just as well, but Immich then depends on a second box.

### The procedure: `docs/runbooks/immich-db-lxc.md`
Built in two PRs (2026-12-27): **#126** (the LXC in `opentofu/proxmox/guests.tf`, `scripts/immich-db-lxc-setup.sh`,
the runbook; merging deploys nothing) and **#127**, a draft that is merged only at the runbook's cutover step.
The runbook is the source of truth for the steps. What changed from the first draft of this appendix:

- **No Service + EndpointSlice.** Argo CD 3 excludes `EndpointSlice` and `Endpoints` from syncing by default
  (`resource.exclusions` in the upstream `argocd-cm`), so a slice in git would never be applied. Immich reaches
  the LXC by IP (`DB_HOSTNAME: "192.168.68.9"`), like Redis. This affects item 16 too.
- **No extra backup cron.** Immich's own nightly `pg_dumpall` already lands in the library on TrueNAS. A vzdump
  job for the LXC stays under item 1.
- **pgvecto.rs is skipped at restore, not dropped beforehand.** The old database stays untouched for rollback.
- **Row counts are exact** (`count(*)` per table through the script's `counts`), not `n_live_tup` estimates.
- **Postgres major upgrades** mean a new LXC and the same dump/restore, never `pg_upgrade` in place.
