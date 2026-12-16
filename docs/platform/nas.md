# NAS — TrueNAS (192.168.68.106)

> **Status (Dec 2026): migration in progress.** The TrueNAS box replaces the old file-server LXC
> (`192.168.68.50`, NFS `/data/...`). **Immich is first** (`docs/runbooks/nas-migration-immich.md`);
> every other app still mounts `.50` until its own cutover. Order: Immich → `media` + qBittorrent →
> CSI driver → *arr apps → local-path volumes → Actual / Karakeep / Wealthfolio.

| | |
|---|---|
| Box | TrueNAS Community 25.x, **bare metal** |
| Pool | `tank` — 2 × 16 TB **mirror** (~14.5 TiB usable; keep it under ~80 %) |
| Network | **10 GbE**, same switch as the Proxmox hosts (2.5 GbE each) |
| Web UI | `https://192.168.68.106` (login `truenas_admin`) |
| Offsite backup | none, by choice — snapshots are the only undo, so retention is generous |

---

## 1. Dataset layout

Datasets are grouped by **how they are protected** (one recursive snapshot task per parent), and
anything that must be moved/hardlinked together lives in **one** dataset.

```
tank
├── photos/                TIER 1 · hourly 2d / daily 30d / weekly 6mo · encrypted (auto-unlock)
│   └── immich             static NFS PV → Immich (the WHOLE upload folder, incl. backups/ = DB dumps)
├── data/                  TIER 1 · same snapshots · encrypted                       (later)
│   ├── actual             static NFS PV
│   ├── karakeep           static NFS PV
│   └── wealthfolio        static NFS PV (today on local-path — on the Proxmox disk, no snapshots)
├── media                  TIER 2 · ONE dataset (TRaSH layout, hardlinks) · daily 7–14d   (later)
│                          torrents/ + library/{movies,tv,music,manga,comics,books/{calibre,ingest}}
├── k8s/                   TIER 3 · owned by a CSI driver (iscsi/ + nfs/) — rebuildable state  (later)
└── backups/               Proxmox vzdump target (Maproot root, Proxmox IP only)              (later)
```

Rules behind it:
- **Never store files in the pool root**, and never share a parent — NFS does not cross dataset
  boundaries, so a shared parent shows its children as empty folders. One share per child dataset.
- **Static PVs (hand-named, `Retain`) for data you care about**; a CSI driver only for rebuildable state.
- **Never NFS for SQLite-heavy apps (*arr), Prometheus or Postgres** — those get iSCSI (block) via CSI.
  Actual / Karakeep / Wealthfolio stay on NFS on purpose: one replica, `Recreate`, mostly idle.
- **Gatus + Bark stay on local-path** — the alerting must survive a NAS outage.

## 2. Dataset settings

| Setting | Value | Why |
|---|---|---|
| Preset | **Generic** | POSIX ACLs; the SMB preset fights uid-based NFS and `chmod` |
| Compression | `lz4` (default) | free; early-aborts on photos |
| Record size | `1M` on `photos`, `media`; default `128K` on `data` | big files ↔ big blocks. Applies to NEW writes only — set before copying |
| Atime | off | no write on every read |
| Sync | `standard` (only `downloads`/torrents may use `disabled`) | the apps' fsyncs must mean something |
| Encryption | on for `photos` + `data`, key auto-unlocked by TrueNAS, **key file kept off the NAS** | protects a pulled/RMA'd disk; can only be set at creation |
| Quota | `photos/immich` 4 TiB | the PV's `capacity` is only a label — the ZFS quota actually stops a runaway |

## 3. Identities (uid / gid)

NFS only carries **numbers**. The TrueNAS user exists so the number has a name; the pod's
`runAsUser`/`runAsGroup` (or `PUID`/`PGID`) must use the **same** number.

One shared group, one user per app (or per app *stack* where sharing is the point):

| Name | Kind | ID | Owns | Mode |
|---|---|---|---|---|
| `homelab` | group | **2000** | every app dataset's group; `will` is a member | – |
| `media` | user | 2001 | `media` (qBittorrent, *arr, Jellyfin, Kavita, Suwayomi, Calibre) | 775 |
| `immich` | user | **2101** | `photos/immich` | 750 dirs / 640 files |
| `actual` | user | 2201 | `data/actual` | 700 |
| `wealthfolio` | user | 2202 | `data/wealthfolio` | 700 |
| `karakeep` | user | 2203 | `data/karakeep` | 750 |

- **2000-range on purpose:** 1000–1999 are Linux logins (`sysadmin` on the nodes is 1000), 3000+ are
  TrueNAS's own users. Block = tier: 20xx media, 21xx photos, 22xx data; `x000`/`x100` left for groups.
- Service users: password disabled, shell `nologin`, no SMB, no roles, no sudo.
- ⚠️ **The repo still runs most apps as uid 1000** (the old convention). Each app moves to its ID
  above as part of its own cutover — never flip one without re-owning its files.
- **Immich runs as root** until phase 3 of its runbook, hence Maproot root on its share.

Created so far: `homelab` (2000), `immich` (2101).

## 4. NFS shares

| Share path | Hosts | Maproot | Mapall |
|---|---|---|---|
| `/mnt/tank/photos/immich` | `192.168.68.62`, `192.168.68.63` (+ `192.168.68.50` during the copy only) | **root / root** until Immich runs non-root, then blank | blank |

- **Hosts = the two k3s nodes only.** NFS (AUTH_SYS) trusts the uid the client claims, so the IP list
  is the real access control.
- No `mountOptions` on the PVs: the kernel default is a `hard` mount (a NAS reboot freezes pods
  instead of corrupting files) at the highest NFS version both ends speak.

## 5. Snapshots

**Data Protection → Periodic Snapshot Tasks**, recursive on the parent:

| Dataset | Tasks |
|---|---|
| `photos` | hourly keep 2 days · daily keep 30 days · weekly keep 6 months |
| `data` | same as photos (when created) |
| `media` | daily keep 7–14 days (torrent churn is pinned until expiry) |

Also check **scrub** (monthly, on by default) and **S.M.A.R.T.** tests (short weekly, long monthly) with
alerts on — on a 2-disk mirror the resilver after a failure is the risky window.

## 6. Monitoring

Gatus `infra / NAS (TrueNAS NFS)` — TCP `192.168.68.106:2049` every minute, Bark on failure.
The old `infra / NFS file server` (.50) check stays until the last app has moved.
