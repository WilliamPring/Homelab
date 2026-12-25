# *arr stack: Prowlarr, Sonarr, Radarr, Lidarr, Bazarr

Automated movies, TV, and music. Seerr requests → Sonarr/Radarr/Lidarr find via Prowlarr → qBittorrent downloads (Mullvad) → hardlink to library → Bazarr subtitles → Jellyfin/Navidrome plays.

| App | URL | Port | DB | Media mount |
|---|---|---|---|---|
| Prowlarr | `prowlarr.williampring.ca` | 9696 | `prowlarr` + `prowlarr_log` | none |
| Sonarr | `sonarr.williampring.ca` | 8989 | `sonarr` + `sonarr_log` | `tank/media` → `/data` |
| Radarr | `radarr.williampring.ca` | 7878 | `radarr` + `radarr_log` | `tank/media` → `/data` |
| Lidarr | `lidarr.williampring.ca` | 8686 | `lidarr` + `lidarr_log` | `tank/media` → `/data` |
| Bazarr | `bazarr.williampring.ca` | 6767 | `bazarr` | `tank/media/library` → `/data/library` |
| FlareSolverr | none (ClusterIP only) | 8191 | none | none |

**Runs as:** `arr` (2103:3001), UMASK 002
**Secrets:** OpenBao `homelab/{sonarr,radarr,lidarr,prowlarr}` → `API_KEY`, `POSTGRES_PASSWORD`; `homelab/bazarr` → `POSTGRES_PASSWORD`

## Hardlinks require one mount
qBittorrent, Sonarr, Radarr all mount `tank/media` at `/data`. Finished downloads are hardlinked into the library — no second copy.

```
/mnt/tank/media (2103:3001, 775)
├── torrents/{incomplete,tv,movies,music}
└── library/{tv,movies,music}
```

## Setup
1. **TrueNAS:**
   ```bash
   mkdir -p /mnt/tank/media/torrents/{incomplete,tv,movies,music} /mnt/tank/media/library/{tv,movies,music}
   chown -R 2103:3001 /mnt/tank/media/torrents /mnt/tank/media/library/tv /mnt/tank/media/library/movies /mnt/tank/media/library/music
   chmod -R 775 /mnt/tank/media/torrents /mnt/tank/media/library/tv /mnt/tank/media/library/movies /mnt/tank/media/library/music
   ```
2. qBittorrent setup first (see qbittorrent README)
3. **Postgres LXC:** `sh postgres-app-setup.sh lidarr lidarr_log` (and sonarr, radarr, prowlarr, bazarr, seerr)
4. **OpenBao:** Add all secrets before syncing
   ```bash
   bao kv put homelab/sonarr API_KEY=$(openssl rand -hex 16) POSTGRES_PASSWORD=<from step 3>
   # repeat for radarr, prowlarr, bazarr, seerr
   ```
5. Sync in order: prowlarr, sonarr, radarr, lidarr, then bazarr

## Wiring
In-cluster URLs: `http://<app>.media.svc.cluster.local:<port>`

1. Sonarr/Radarr/Lidarr → Media Management: root folder `/data/library/{tv,movies,music}`, "Use Hardlinks" on
2. Sonarr/Radarr/Lidarr → Download Clients: `qbittorrent.media.svc.cluster.local:8080`, category `tv`/`movies`/`music`
3. Prowlarr → Settings → Apps: add Sonarr/Radarr/Lidarr, then add indexers (pushes to all)
4. Bazarr → Settings → Sonarr/Radarr: same addresses and keys
5. Connect Seerr and Jellyfin separately

## FlareSolverr
Solves Cloudflare challenges for indexers that need it. Stateless, no secret, no storage.
**Never exposed** (no Ingress, no NodePort, not on the Cloudflare tunnel): it has no auth and will fetch any URL for whoever asks.

1. Sync `flaresolverr` (manual sync, like the rest of the stack).
2. Prowlarr → Settings → Indexers → + → FlareSolverr: host `http://flaresolverr.media.svc.cluster.local:8191/`, tag `flaresolverr`.
3. Give that tag only to indexers that fail with a Cloudflare error. Untagged indexers never use it.
