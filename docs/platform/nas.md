# NAS (TrueNAS, 192.168.68.106)

TrueNAS Community 25.x on bare metal. Pool `tank` is a 2 × 16 TB mirror (~14.5 TiB usable), 10 GbE on
the same switch as the Proxmox hosts. Web UI: `https://192.168.68.106`, user `truenas_admin`.

It replaces the old file-server LXC (192.168.68.50). Apps move one at a time; Immich is first
(`docs/runbooks/nas-migration-immich.md`). Everything else still mounts .50 until its turn.

## Layout

```
tank
├── photos/            hourly 2d, daily 30d, weekly 6mo · encrypted
│   └── immich         Immich's whole upload folder
├── data/              same snapshots · encrypted (later: actual, karakeep, wealthfolio)
├── media              one dataset for the media stack, TRaSH layout (later)
├── k8s/               CSI-managed volumes for rebuildable app state (later)
└── backups/           Proxmox vzdump (later)
```

Parents are grouped by how much I care about the data, so one recursive snapshot task covers each.
Things that get moved or hardlinked between each other (downloads → library) share one dataset.

A few rules:
- Share each child dataset on its own. NFS doesn't cross dataset boundaries.
- Precious data gets a static, hand-named PV with `Retain`. Rebuildable stuff can use a CSI driver.
- No SQLite-heavy apps (*arr), Prometheus or Postgres on NFS. Those go on iSCSI.
- Gatus and Bark stay on local-path so alerts still work when the NAS is down.

Dataset defaults: Generic preset, lz4, atime off, sync standard. Record size 1M on `photos` and `media`
(set it before copying data in). Encryption uses TrueNAS's auto-unlock key; keep a copy of the key
file somewhere other than the NAS. `photos/immich` has a 4 TiB quota.

## Users and groups

NFS only sends uid/gid numbers, so the number on the TrueNAS user has to match what the pod runs as.

| Name | ID | Owns |
|---|---|---|
| group `homelab` | 2000 | group on every app dataset; `will` is a member |
| `media` | 2001 | `media` (whole media stack) |
| `immich` | 2101 | `photos/immich` |
| `actual`, `wealthfolio`, `karakeep` | 2201–2203 | their `data/` datasets |

2000s keep clear of Linux logins (1000s) and TrueNAS users (3000+). Service users have no password,
no shell, no SMB. Only `homelab` and `immich` exist so far. Most apps in the repo still run as 1000;
each switches to its own ID when it moves.

## Shares

`/mnt/tank/photos/immich` is shared to the two k3s nodes (.62, .63). Maproot is root for now because
Immich runs as root; that goes away once Immich runs as 2101. No `mountOptions` on the PVs, so the
mount is `hard` by default (a NAS reboot freezes pods rather than corrupting files).

Gatus checks `192.168.68.106:2049` every minute (`infra / NAS (TrueNAS NFS)`).
