# Jellyfin

Movie and TV server. Library on NFS (read-only), config/state on local-path.

**URLs:** `https://jellyfin.williampring.ca` · LAN `http://192.168.68.62:30096` (no Tailscale)

**Storage:** Library NFS `192.168.68.50:/data/library` (ro) · Config local-path PVC `jellyfin-config` (20Gi)

**Runs as:** `arr` (2103:3001)

## Setup
1. Sync in Argo, open URL, run wizard, create admin
2. Add libraries: Movies `/data/library/movies`, Shows `/data/library/tv`
3. Turn off "Save artwork/NFO into media folders" (NFS is read-only)
4. Dashboard → Networking: leave published URL (from `JELLYFIN_PublishedServerUrl`)

## Sonarr/Radarr integration
Dashboard → API Keys → add key. In Sonarr/Radarr → Settings → Connect → Emby/Jellyfin: `jellyfin.media.svc.cluster.local:8096` + key.

## Clients
- iPhone/iPad: Swiftfin or Infuse. Server `https://jellyfin.williampring.ca`
- LAN TV: Jellyfin app, `http://192.168.68.62:30096`
- Quick Connect: enable in Dashboard → General (no password typing on new devices)