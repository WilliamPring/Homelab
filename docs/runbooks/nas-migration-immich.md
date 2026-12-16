# Runbook — move Immich's photo library to TrueNAS

**From** `192.168.68.50:/data/images` (old file-server LXC) **to** `192.168.68.106:/mnt/tank/photos/immich`
(TrueNAS, dataset `tank/photos/immich`). Background and the full NAS layout: `docs/platform/nas.md`.

**Why this works without touching the database:** Immich stores each file's path *as seen inside the
container*. The PV still mounts at the same container path — only the NFS server behind it changes — so
every path in Postgres stays valid. Postgres itself (`immich-postgres`, local-path) does not move.
Matches the official guidance: copy everything incl. the hidden `.immich` marker in each folder, with
rsync so ownership/permissions survive (docs.immich.app → Install → TrueNAS, and Backup & Restore).

| Phase | What | Immich |
|---|---|---|
| 0 | TrueNAS setup | running on .50 |
| 1 | first copy (bulk, ~30–60 min for ~500 GB) | running on .50 |
| 2 | **cutover**: final copy + PV swap (this PR) | **down ~15 min** |
| 3 | run Immich as uid 2101, drop Maproot root (separate PR) | down ~5 min |
| 4 | cleanup, weeks later | – |

Who does what: **you** run TrueNAS / shell / `kubectl`; the git change is this PR. Argo sync is manual
for `immich-prereqs` and `immich`, so **merging is safe at any time** — nothing changes until you sync,
and a sync before step 2.3 just fails (the PV's `spec.nfs` is immutable).

---

## Phase 0 — TrueNAS setup (once)

1. **Group + user** (Credentials). TrueNAS can't edit an ID afterwards — get it right at creation.
   - Groups → Add: `homelab`, **GID 2000**, no privileges, not an SMB group.
   - Users → Add: `immich`, **UID 2101**, untick *Create New Primary Group*, primary group `homelab`,
     *Disable Password*, shell `nologin`, SMB off, no roles, no sudo.
   - Edit `will` → auxiliary groups → add `homelab` (lets you browse the photos read-only later).
   - Check (System → Shell): `id immich` → `uid=2101(immich) gid=2000(homelab)`.
2. **Datasets** (Datasets → select `tank` → Add Dataset).
   - `photos`: preset **Generic**, **Encryption on** (key auto-unlocked; *download the key file* and keep
     it off the NAS), Advanced → **Record Size 1M**, **Atime off**.
   - select `photos` → Add Dataset → `immich` (inherits the above), **Quota 4 TiB**.
   - Permissions on `photos/immich` → Edit → User `immich`, Group `homelab`, mode **750**.
3. **NFS share** (Shares → NFS → Add).
   - Path `/mnt/tank/photos/immich`.
   - Hosts: `192.168.68.62`, `192.168.68.63`, and **temporarily `192.168.68.50`** (for the copy).
   - **Maproot User = `root`, Maproot Group = `root`** (`wheel` if `root` isn't offered) — Immich runs
     as root today; without this the NAS squashes it to `nobody` and Immich can't write.
   - Mapall blank. Enable the NFS service + *Start Automatically*.
4. **Snapshots** (Data Protection → Periodic Snapshot Tasks), dataset `photos`, recursive:
   hourly keep 2 days · daily keep 30 days · weekly keep 6 months.
5. **Test from the worker** (`ssh sysadmin@192.168.68.62`):
   ```bash
   showmount -e 192.168.68.106                     # lists /mnt/tank/photos/immich
   sudo mount -t nfs 192.168.68.106:/mnt/tank/photos/immich /mnt
   sudo touch /mnt/nfs-test && ls -ln /mnt/nfs-test   # works = Maproot root is effective
   sudo rm /mnt/nfs-test && sudo umount /mnt
   ```

## Phase 1 — first copy (Immich keeps running)

Run it **inside the old file server** (`.50`, a *privileged* LXC — `cat /proc/self/uid_map` shows
`0 0 4294967295`): the photos are local there, and the NAS share is mounted over NFS. The data goes
server → server; your laptop only drives the session.

```bash
# inside the file server (.50)
apk add nfs-utils rsync tmux
mkdir -p /mnt/nas-immich
mount -t nfs 192.168.68.106:/mnt/tank/photos/immich /mnt/nas-immich
```
If `mount` says *permission denied / not permitted*: Proxmox blocks NFS in containers by default. On the
Proxmox host: `pct set <ctid> -features mount=nfs && pct reboot <ctid>` (briefly interrupts Immich's
library — pick a quiet moment), then mount again.

```bash
tmux new -s immich                      # survives a dropped session: Ctrl-b d / tmux attach -t immich
rsync -aH --info=progress2 --chown=2101:2000 --chmod=D750,F640 \
  /data/images/ /mnt/nas-immich/
```
- **Trailing slashes matter** — they copy the *contents* of `images` into the share.
- `--chown`/`--chmod` land every file as `immich:homelab` 750/640 straight away (phase 3 then needs no
  chown). Immich, running as root via Maproot, can read/write them regardless.

Check:
```bash
du -sh /data/images /mnt/nas-immich               # close
ls -ln /mnt/nas-immich                            # 2101 2000
find /mnt/nas-immich -maxdepth 2 -name .immich    # one per folder: library upload thumbs encoded-video profile backups
```
Leave the share mounted — phase 2 reuses it.

## Phase 2 — cutover (~15 min downtime)

1. **Stop Immich** (sync is manual, so Argo won't undo this):
   ```bash
   kubectl -n media get deploy | grep immich           # names: immich-server, immich-machine-learning
   kubectl -n media scale deploy immich-server immich-machine-learning --replicas=0
   kubectl -n media get pods | grep immich             # wait until only immich-postgres is left
   ```
2. **Final copy** (inside .50) — preview, then for real. `--delete` only removes files from the *NAS
   copy* that no longer exist on .50 (photos deleted since phase 1):
   ```bash
   rsync -aH --delete --dry-run --chown=2101:2000 --chmod=D750,F640 /data/images/ /mnt/nas-immich/ | tail
   rsync -aH --delete --info=progress2 --chown=2101:2000 --chmod=D750,F640 /data/images/ /mnt/nas-immich/
   ```
3. **Drop the old claim** — files stay on BOTH servers (`Retain`). PVC first; it only goes once no pod
   uses it:
   ```bash
   kubectl -n media delete pvc immich-library
   kubectl delete pv immich-library-nfs
   ```
4. **Merge this PR**, then in Argo: **sync `immich-prereqs`** (recreates PV + PVC on .106), then **sync
   `immich`** (brings the replicas back).
5. **Verify:**
   ```bash
   kubectl get pv immich-library-nfs -o jsonpath='{.spec.nfs.server}{"\n"}'   # 192.168.68.106
   kubectl -n media get pvc immich-library                                    # Bound
   kubectl -n media logs deploy/immich-server | head -50                      # no .immich / EACCES errors
   ```
   - open an **old** photo full-size, play an old video;
   - **upload a test photo** from the phone (proves writes work);
   - Gatus `infra / NAS (TrueNAS NFS)` is green.
6. **Unmount on .50** and remove `192.168.68.50` from the share's Hosts:
   ```bash
   umount /mnt/nas-immich
   ```

**Rollback:** scale to 0 → delete the PVC + PV → revert this commit → sync `immich-prereqs`, `immich`.
.50 was never modified, so you are back exactly where you started (minus uploads made on the NAS since
step 4 — copy those back first if any).

## Phase 3 — Immich as uid 2101 (separate PR, days later)

Goal: no root anywhere. The PR sets the pods' security context to `runAsUser: 2101`,
`runAsGroup: 2000`, `fsGroup: 2000` (checking how the chart applies it to server *and*
machine-learning, whose model cache must stay writable). Then:
1. scale Immich to 0;
2. TrueNAS → edit the share → **clear Maproot User/Group** (root is squashed again);
3. merge + sync `immich`; verify as in 2.5, especially the **upload**.

Files are already `2101:2000` from the copy, so no chown. Rollback = Maproot root back + revert.

## Phase 4 — cleanup (2–4 weeks later)

- Delete `/data/images` on .50 once you're confident (it is the rollback until then).
- The `.50` Gatus check, Homepage's NFS tile/disk widget and CLAUDE.md's `.50` references go when the
  **last** app has moved, not now.
