# Seerr

Request movies/TV → sends to Radarr/Sonarr. Users sign in with Jellyfin account.

**URL:** `https://requests.williampring.ca` (Tailscale only)

**Storage:** DB Postgres LXC (`seerr` role/DB) · Config local-path `/app/config` (settings.json only)

**Secrets:** OpenBao `homelab/seerr` → `DB_PASS`

## Setup
```bash
# Postgres LXC
./postgres-app-setup.sh seerr
```
Add `DB_PASS` to OpenBao `homelab/seerr`, sync in Argo. Open URL → sign in with Jellyfin admin.

Connect Radarr (`radarr.media.svc.cluster.local:7878`) and Sonarr (`sonarr.media.svc.cluster.local:8989`) with API keys. Set Application URL in Settings.