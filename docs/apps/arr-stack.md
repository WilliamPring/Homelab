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
- Runs as `arr` (PUID 2103, PGID 3001), UMASK 002, same as qBittorrent.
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
5. **Sync** prowlarr, sonarr, radarr, then bazarr.
6. **Create the Sonarr/Radarr/Prowlarr logins**: First login below. There is no signup on the first visit: until a user exists, the login page accepts **nothing**.

## First login (Sonarr, Radarr, Prowlarr)
The deployments force the login on (`<APP>__AUTH__METHOD=Forms`, `<APP>__AUTH__REQUIRED=Enabled`). The apps only
show their own "Authentication Required → create a user" screen while auth is OFF, so on a fresh install you get a
login page and no user. Users live in Postgres (`Users` table), so this is needed once per app, not per pod.

**Way 1: switch auth off for a minute, then let Argo put it back.** One app at a time (Radarr shown):
```bash
sudo k3s kubectl -n media set env deploy/radarr RADARR__AUTH__METHOD=None
sudo k3s kubectl -n media rollout status deploy/radarr
```
1. Open `https://radarr.williampring.ca`: *Authentication Required* appears → **Forms (Login Page)**, **Enabled**,
   your username + password → Save.
2. Argo → **radarr** shows OutOfSync (the env differs from git) → **Sync**. Auth is forced on again, the user stays.
3. Log in. Check on the Postgres LXC: `su postgres -c "psql -d radarr -c 'SELECT \"Username\" FROM \"Users\";'"`.

While auth is off the app is open to your tailnet only, never the internet; just don't leave it off. Never put
`None` in git. Same trick to reset a forgotten password: auth off → Settings → General → Security → new
password → Sync.

**Way 2: set the user through the API, no open window.** The API key is already in the pod's env:
```bash
read -rsp 'Password: ' PW; echo
printf '%s\n' "$PW" | sudo k3s kubectl -n media exec -i deploy/radarr -- sh -c 'read -r PW; B=http://localhost:7878/api/v3/config/host
curl -fsS -H "X-Api-Key: $RADARR__AUTH__APIKEY" $B | jq --arg u william --arg p "$PW" ".username=\$u|.password=\$p|.passwordConfirmation=\$p" |
curl -fsS -X PUT -H "X-Api-Key: $RADARR__AUTH__APIKEY" -H "Content-Type: application/json" --data @- $B/1 >/dev/null && echo OK'
unset PW
```
`OK` = done. If the pod has no `jq`, run `jq` on the master between two `kubectl exec` calls.

| App | `deploy/` | env var to flip | port | API | key env var |
|---|---|---|---|---|---|
| Radarr | `radarr` | `RADARR__AUTH__METHOD` | `7878` | `api/v3` | `$RADARR__AUTH__APIKEY` |
| Sonarr | `sonarr` | `SONARR__AUTH__METHOD` | `8989` | `api/v3` | `$SONARR__AUTH__APIKEY` |
| Prowlarr | `prowlarr` | `PROWLARR__AUTH__METHOD` | `9696` | **`api/v1`** | `$PROWLARR__AUTH__APIKEY` |

⚠️ Never "reset" by deleting rows from `Users`: that is exactly the state where nobody can log in.

## Wiring (once, in the UIs)
Use the in-cluster addresses: `http://<app>.media.svc.cluster.local:<port>`. Get an API key with `bao kv get -field=API_KEY homelab/<app>`.
1. **Sonarr / Radarr → Settings → Media Management**: root folder `/data/library/tv` (Sonarr), `/data/library/movies` (Radarr). Keep **Use Hardlinks instead of Copy** on.
2. **Sonarr / Radarr → Settings → Download Clients → qBittorrent**: host `qbittorrent.media.svc.cluster.local`, port `8080`, your WebUI login, category `tv` / `movies`. No Remote Path Mapping: the paths match.
3. **Prowlarr → Settings → Apps**: add Sonarr and Radarr (Prowlarr server `http://prowlarr.media.svc.cluster.local:9696`, plus each app's URL and key). Then add indexers in Prowlarr only: it pushes them to both.
4. **Bazarr → Settings → Sonarr / Radarr**: the same addresses and keys. Paths match, so no path mapping. Set your languages, add providers, and turn on login (Settings → General → Security).
5. **Seerr** and **Jellyfin**: `seerr.md`, `jellyfin.md`.
6. Quality profiles: the TRaSH Guides (trash-guides.info) custom formats are the standard. Recyclarr can sync them from git later.

## Day to day
- Add something: request it in Seerr (`requests.williampring.ca`), or add it directly in Sonarr/Radarr.
- Stuck in the queue: Activity → Queue in Sonarr/Radarr. "Not a hardlink" or a slow import means the paths are on different mounts (see above).
- Updates come as Renovate PRs. Each app migrates its database on start, so read the release notes, then merge and Sync.

## Login and Pocket ID
The ARRs have no OIDC: each keeps its own Forms login. Auth is `Enabled`, not `DisabledForLocalAddresses`, because Traefik's pod IP counts as a local address and would let everyone in through the Ingress. Putting them behind Pocket ID later means Traefik forward-auth plus a bypass for `/api` (API key) calls. Not done.

## Homepage widgets
The tiles have no widgets yet. A widget needs the app's API key as a `HOMEPAGE_VAR_*` in `homepage-secret`. Homepage auto-syncs, so add the keys to OpenBao `homelab/homepage` **before** merging the widget change.

## Gotchas
- Pod crash-loops on start with a Postgres error: the DB, role or pg_hba line is missing, or the password in OpenBao is stale (re-running the script resets it).
- `Permission denied` on import: the folder isn't owned by 2103:3001 or isn't group-writable. `ls -ln /mnt/tank/media/library` on TrueNAS.
- Prowlarr searches go out from your home IP, not Mullvad. Only qBittorrent's peer traffic is VPN-only.
- A tracker behind a Cloudflare challenge needs FlareSolverr. Not deployed.
