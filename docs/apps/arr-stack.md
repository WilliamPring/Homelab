# *arr stack: Prowlarr, Sonarr, Radarr, Bazarr

Automated movies and TV. Seerr takes a request, Sonarr/Radarr find it through Prowlarr's indexers, qBittorrent downloads it (Mullvad only), Sonarr/Radarr hardlink it into the library, Bazarr adds subtitles, and Jellyfin plays it.

```
Seerr ──request──▶ Sonarr / Radarr ──search──▶ Prowlarr ──▶ indexers (home IP, HTTPS API)
                        │ grab
                        ▼
                   qBittorrent ──peers──▶ Mullvad only     writes /data/torrents/{tv,movies}
                        │ done
                        ▼
                   Sonarr / Radarr  HARDLINK → /data/library/{tv,movies} ──▶ Jellyfin, Bazarr
```

| App | URL (Tailscale) | Port | Database (Postgres .7) | Media mount |
|---|---|---|---|---|
| Prowlarr | `prowlarr.williampring.ca` | 9696 | `prowlarr` + `prowlarr_log` | none |
| Sonarr | `sonarr.williampring.ca` | 8989 | `sonarr` + `sonarr_log` | tank/media → `/data` |
| Radarr | `radarr.williampring.ca` | 7878 | `radarr` + `radarr_log` | tank/media → `/data` |
| Bazarr | `bazarr.williampring.ca` | 6767 | `bazarr` | tank/media/library → `/data/library` |

- Manifests: `kubernetes/apps/media/{prowlarr,sonarr,radarr,bazarr}/`, namespace `media`. Manual sync. Renovate PRs carry `db-migration`.
- Images: LinuxServer, **stable** tags only (`<version>-ls<n>`). A regex rule in `renovate.json` parses them and skips the develop/nightly tags.
- Runs as `arr` (PUID 2103, PGID 3001), UMASK 002, same as qBittorrent. Who owns what on TrueNAS: `docs/platform/nas.md`.
- Config (`config.xml`, logs, posters) on local-path. The databases are on the Postgres LXC, so there is no SQLite on NFS and no state to lose with a node.
- Secrets: OpenBao `homelab/{sonarr,radarr,prowlarr}` → `API_KEY`, `POSTGRES_PASSWORD`; `homelab/bazarr` → `POSTGRES_PASSWORD`.

## Why one `/data` mount (hardlinks)
A finished download and its library copy are the **same file** (a hardlink): no second copy on disk, and qBittorrent keeps seeding while Jellyfin plays it. A hardlink only works inside one filesystem. So qBittorrent, Sonarr and Radarr all mount the whole `tank/media` dataset at the same `/data` path. Never split `torrents/` and `library/` into separate datasets or separate mounts, or imports silently become copies.

```
/mnt/tank/media            (dataset tank/media, owner 2103:3001, 775)
├── torrents/{incomplete,tv,movies}   qBittorrent
└── library/{tv,movies}               Sonarr / Radarr import here; Jellyfin + Bazarr read
    (library/manga, books, … are Kavita/Calibre's, untouched)
```

## Setup (in order)
1. **TrueNAS**, as root:
   ```bash
   mkdir -p /mnt/tank/media/torrents/{incomplete,tv,movies} /mnt/tank/media/library/{tv,movies}
   chown -R 2103:3001 /mnt/tank/media/torrents /mnt/tank/media/library/tv /mnt/tank/media/library/movies
   chmod -R 775 /mnt/tank/media/torrents /mnt/tank/media/library/tv /mnt/tank/media/library/movies
   ```
2. **qBittorrent onto TrueNAS** first: `qbittorrent.md` → Move to TrueNAS.
3. **Postgres LXC** (.7), as root. Each run prints that role's password:
   ```bash
   sh postgres-app-setup.sh sonarr sonarr_log
   sh postgres-app-setup.sh radarr radarr_log
   sh postgres-app-setup.sh prowlarr prowlarr_log
   sh postgres-app-setup.sh bazarr
   sh postgres-app-setup.sh seerr
   ```
4. **OpenBao**, before any Sync (ESO writes nothing until every key exists):
   ```bash
   bao kv put homelab/sonarr   API_KEY=$(openssl rand -hex 16) POSTGRES_PASSWORD=<from step 3>
   bao kv put homelab/radarr   API_KEY=$(openssl rand -hex 16) POSTGRES_PASSWORD=<…>
   bao kv put homelab/prowlarr API_KEY=$(openssl rand -hex 16) POSTGRES_PASSWORD=<…>
   bao kv put homelab/bazarr   POSTGRES_PASSWORD=<…>
   bao kv put homelab/seerr    DB_PASS=<…>
   ```
5. **Sync** prowlarr, sonarr, radarr, then bazarr. Open each one: the first visit asks you to create the login (Forms auth is forced on).

## Wiring (once, in the UIs)
Use the in-cluster addresses: `http://<app>.media.svc.cluster.local:<port>`. Get an API key with `bao kv get -field=API_KEY homelab/<app>`.
1. **Sonarr / Radarr → Settings → Media Management**: root folder `/data/library/tv` (Sonarr), `/data/library/movies` (Radarr). Keep **Use Hardlinks instead of Copy** on.
2. **Sonarr / Radarr → Settings → Download Clients → qBittorrent**: host `qbittorrent.media.svc.cluster.local`, port `8080`, your WebUI login, category `tv` / `movies`. No Remote Path Mapping: the paths match.
3. **Prowlarr → Settings → Apps**: add Sonarr and Radarr (Prowlarr server `http://prowlarr.media.svc.cluster.local:9696`, plus each app's URL and key). Then add indexers in Prowlarr only: it pushes them to both.
4. **Bazarr → Settings → Sonarr / Radarr**: the same addresses and keys. Paths match, so no path mapping. Set your languages, add providers, and turn on login (Settings → General → Security).
5. **Seerr** and **Jellyfin**: `seerr.md`, `jellyfin.md`.
6. Quality profiles: the TRaSH Guides (trash-guides.info) custom formats are the standard. Recyclarr can sync them from git later.

## Using it
- **A movie**: Radarr → Add New → search → root `/data/library/movies`, a quality profile, tick *Start search* → Add.
- **A show**: Sonarr → Add New → search → root `/data/library/tv`, Monitor `All Episodes` (or `Future Episodes`), tick *Start search* → Add. Monitored shows then download each new episode by themselves.
- Or request it in Seerr (`requests.williampring.ca`), if you run it: it does the above for you.
- Then: indexers (Prowlarr) → qBittorrent via Mullvad → hardlink into `library/` → Jellyfin refreshes → Bazarr adds subtitles.
- **Progress**: Activity → Queue in Sonarr/Radarr; Wanted → Missing for what it is still looking for.
- **Delete** in Sonarr/Radarr with *Delete files*, never in Jellyfin or on the NAS (they'd re-download it). Disk space comes back once the torrent is removed from qBittorrent too (seeding limits).
- Updates come as Renovate PRs. Each app migrates its database on start: read the release notes, merge, Sync.

| Symptom | Look at |
|---|---|
| Never downloads | Interactive Search (person icon): no results → add indexers in Prowlarr |
| Stuck at 0% | no seeders; pick another release in Interactive Search |
| Downloaded, not imported | Activity → Queue, hover the warning icon. Usually ownership (`2103:3001`, `docs/platform/nas.md`) or an unparsable name |
| Imported, not in Jellyfin | Settings → Connect → Emby/Jellyfin, or Jellyfin → Scan All Libraries |
| No subtitles | Bazarr → Wanted; add providers |

## Logins
| App | Login |
|---|---|
| Sonarr, Radarr, Prowlarr | created on the first visit (Forms auth is forced on) |
| Bazarr | none until Settings → General → Security → Form. Turn it on. |
| Jellyfin | the admin from its wizard |
| Seerr | your Jellyfin account |
| qBittorrent | `admin` + the password you set (`qbittorrent.md`) |

Apps talk to each other with API keys (`bao kv get -field=API_KEY homelab/<app>`), not these logins; only the
qBittorrent download client uses its WebUI login.
Forgot a Sonarr/Radarr/Prowlarr login: the users live in Postgres. On the LXC:
`su postgres -c "psql -d sonarr -c 'DELETE FROM \"Users\";'"` (or `-d radarr` / `-d prowlarr`), then
`rollout restart deploy/<app>`: the next visit asks for a new login. Nothing else is touched.

## Login and Pocket ID
The ARRs have no OIDC: each keeps its own Forms login. Auth is `Enabled`, not `DisabledForLocalAddresses`, because Traefik's pod IP counts as a local address and would let everyone in through the Ingress. Putting them behind Pocket ID later means Traefik forward-auth plus a bypass for `/api` (API key) calls. Not done.

## Homepage widgets
The tiles have no widgets yet. A widget needs the app's API key as a `HOMEPAGE_VAR_*` in `homepage-secret`. Homepage auto-syncs, so add the keys to OpenBao `homelab/homepage` **before** merging the widget change.

## Gotchas
- Pod crash-loops on start with a Postgres error: the DB, role or pg_hba line is missing, or the password in OpenBao is stale (re-running the script resets it).
- `Permission denied` on import: the folder isn't owned by 2103:3001 or isn't group-writable. `ls -ln /mnt/tank/media/library` on TrueNAS.
- A Sync fails with `field is immutable`, a pod mounts a path that isn't in git (`/mnt/...`), or a Service has no
  endpoints: an object with the SAME name was left by an older hand-made install, and Argo patched it instead of
  creating ours. Delete that live object (`kubectl -n media delete deploy|svc|pvc <name>`) and Sync again. Old
  objects carry `app.kubernetes.io/name=<app>`; ours only `app=<app>`.
- Prowlarr searches go out from your home IP, not Mullvad. Only qBittorrent's peer traffic is VPN-only.
- A tracker behind a Cloudflare challenge needs FlareSolverr. Not deployed.
