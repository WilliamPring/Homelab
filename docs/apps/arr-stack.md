# *arr stack: Prowlarr, Sonarr, Radarr, Bazarr

Automated movies and TV. Seerr requests → Sonarr/Radarr find via Prowlarr → qBittorrent downloads (Mullvad) → hardlink to library → Bazarr subtitles → Jellyfin plays.

| App | URL | Port | DB | Media mount |
|---|---|---|---|---|
| Prowlarr | `prowlarr.williampring.ca` | 9696 | `prowlarr` + `prowlarr_log` | none |
| Sonarr | `sonarr.williampring.ca` | 8989 | `sonarr` + `sonarr_log` | `tank/media` → `/data` |
| Radarr | `radarr.williampring.ca` | 7878 | `radarr` + `radarr_log` | `tank/media` → `/data` |
| Bazarr | `bazarr.williampring.ca` | 6767 | `bazarr` | `tank/media/library` → `/data/library` |

**Runs as:** `arr` (2103:3001), UMASK 002
**Secrets:** OpenBao `homelab/{sonarr,radarr,prowlarr}` → `API_KEY`, `POSTGRES_PASSWORD`; `homelab/bazarr` → `POSTGRES_PASSWORD`

## Hardlinks require one mount
qBittorrent, Sonarr, Radarr all mount `tank/media` at `/data`. Finished downloads are hardlinked into the library — no second copy.

```
/mnt/tank/media (2103:3001, 775)
├── torrents/{incomplete,tv,movies}
└── library/{tv,movies}
```

## Setup
1. **TrueNAS:**
   ```bash
   mkdir -p /mnt/tank/media/torrents/{incomplete,tv,movies} /mnt/tank/media/library/{tv,movies}
   chown -R 2103:3001 /mnt/tank/media/torrents /mnt/tank/media/library/tv /mnt/tank/media/library/movies
   chmod -R 775 /mnt/tank/media/torrents /mnt/tank/media/library/tv /mnt/tank/media/library/movies
   ```
2. qBittorrent setup first (see qbittorrent README)
3. **Postgres LXC:** `sh postgres-app-setup.sh sonarr sonarr_log` (and radarr, prowlarr, bazarr, seerr)
4. **OpenBao:** Add all secrets before syncing
   ```bash
   bao kv put homelab/sonarr API_KEY=$(openssl rand -hex 16) POSTGRES_PASSWORD=<from step 3>
   # repeat for radarr, prowlarr, bazarr, seerr
   ```
5. Sync in order: prowlarr, sonarr, radarr, then bazarr

## Wiring
In-cluster URLs: `http://<app>.media.svc.cluster.local:<port>`

1. Sonarr/Radarr → Media Management: root folder `/data/library/{tv,movies}`, "Use Hardlinks" on
2. Sonarr/Radarr → Download Clients: `qbittorrent.media.svc.cluster.local:8080`, category `tv`/`movies`
3. Prowlarr → Settings → Apps: add Sonarr/Radarr, then add indexers (pushes to both)
4. Bazarr → Settings → Sonarr/Radarr: same addresses and keys
5. Connect Seerr and Jellyfin separately