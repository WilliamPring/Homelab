# TrueNAS: users, groups and the media layout

TrueNAS (`192.168.68.106`) holds the precious files: `tank/photos` (Immich) and `tank/media` (everything you
watch, read or listen to). Apps reach it over NFS, as static PVs with `Retain` (`storage.yaml` in each app).
NFS checks plain numbers, so the uid/gid a pod runs as has to match who owns the files on TrueNAS. This page is
the one list of those numbers.

## Who is who
| Name on TrueNAS | uid:gid | Used by | Access to `tank/media` |
|---|---|---|---|
| `arr` | **2103:3001** | qBittorrent, Sonarr, Radarr, Prowlarr, Bazarr, Jellyfin (Lidarr later) | owner: reads + writes |
| (Navidrome) | **2102:3001** | Navidrome | group: reads only (its mount is read-only anyway) |
| group **3001** | — | the **media group**: `arr`'s primary group, and every app that touches `tank/media` | rwx (dirs 775, files 664) |

- **3001 is the media group. There is no group 2000.** An early plan had a shared `homelab` group at 2000; the real
  group was created in the TrueNAS UI (which numbers groups from 3000 up) and got 3001. Don't create 2000.
- **Writers use 3001 as their primary group**, not as an extra one. New files take the writer's primary group, so
  that is what keeps every new download readable by the players. It also matters for the LinuxServer images
  (Sonarr, Radarr, qBittorrent, …): their init drops to `PUID`/`PGID` and **discards `supplementalGroups`**, so for
  those, `PGID: "3001"` is the only setting that works.
- **Writers use `UMASK=002`** (files 664, dirs 775), so the other apps in the group can rename, import and delete.
- **One writer uid for the download chain.** qBittorrent, Sonarr and Radarr all run as `arr`: hardlinks and
  cleanup of finished torrents need the same owner.
- Pods that use `securityContext` instead (Jellyfin, Navidrome): `runAsGroup: 3001`, `fsGroup: 3001`.
- uids 2000–2999 are for services on purpose: Linux logins start at 1000 and TrueNAS logins at 3000.

Not on TrueNAS yet (still on the old file server `.50`, as uid 1000): Kavita, Calibre-Web-Automated, Suwayomi.
When they move, they get group 3001 like everything above. Immich runs as root for now (its share has
`maproot = root`); moving it to its own uid is a separate step.

## The media layout (TRaSH)
One dataset, so hardlinks work between downloads and the library:
```
/mnt/tank/media/               dataset tank/media, 2103:3001, 775
├── torrents/                  qBittorrent: incomplete/, tv/, movies/ (music/ later)
└── library/                   the collection: what the readers and players show
    ├── movies/                Radarr → Jellyfin
    ├── tv/                    Sonarr → Jellyfin
    ├── music/                 Navidrome (Lidarr later)
    ├── manga/                 Suwayomi writes, Kavita reads
    ├── comics/                Kavita
    └── books/
        ├── calibre/           the Calibre library: only Calibre writes here, never rename by hand
        └── ingest/            drop folder Calibre imports from
```
New kind of media → a new folder under `library/`, never a new top-level folder or a new dataset (a second
dataset breaks hardlinks).

## Setting ownership
On TrueNAS, as root:
```bash
chown -R 2103:3001 /mnt/tank/media/<folder>
chmod -R u+rwX,g+rwX,o-w /mnt/tank/media/<folder>
ls -ln /mnt/tank/media        # every folder: 2103 3001, drwxrwxr-x
```

## Gotchas
- `Permission denied` in a pod: `ls -ln` the folder on TrueNAS and compare with the pod's uid/gid
  (`kubectl -n media exec deploy/<app> -- id`). Usually a folder left at an old owner (1000, 2001, 2000).
- A new download Jellyfin can't see: the writer's PGID isn't 3001, or its UMASK isn't 002.
- `fsGroup` does nothing on NFS: it never re-owns the files on TrueNAS. Ownership is set on TrueNAS, not in the pod.
