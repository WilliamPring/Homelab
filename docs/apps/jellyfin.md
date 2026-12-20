# Jellyfin

Movie and TV server for what Sonarr and Radarr bring in. `https://jellyfin.williampring.ca` (Tailscale), `http://192.168.68.62:30096` (LAN, for TVs without Tailscale).

- Manifests: `kubernetes/apps/media/jellyfin/`, namespace `media`, on the 32GB worker. Manual sync. Renovate PRs carry `db-migration`.
- Library: NFS **read-only** from TrueNAS `/mnt/tank/media/library`, mounted at `/data/library`: the same paths Sonarr and Radarr use.
- State: SQLite, metadata and artwork on local-path (`jellyfin-config`, 20Gi). Not NFS: SQLite locking breaks on network filesystems. Transcodes and image cache go to an `emptyDir` (`/cache`).
- Runs as `media` (2001:2000). No secret: users are Jellyfin's own.

## Setup
1. The TrueNAS folders from `arr-stack.md` → Setup step 1.
2. Sync in Argo. **Open `https://jellyfin.williampring.ca` right away**: the first visitor runs the wizard and creates the admin.
3. Libraries: Movies → `/data/library/movies`, Shows → `/data/library/tv`. Turn off "Save artwork/NFO into media folders" (the mount is read-only; Jellyfin keeps them in `/config`).
4. Dashboard → Networking: leave the published URL alone. It comes from `JELLYFIN_PublishedServerUrl`.
5. So Sonarr/Radarr can trigger a library refresh: Dashboard → API Keys → add one. In Sonarr/Radarr → Settings → Connect → Emby/Jellyfin: host `jellyfin.media.svc.cluster.local`, port `8096`, that key.

## Clients
- iPhone/iPad: Swiftfin or Infuse (paid, good direct play). Server `https://jellyfin.williampring.ca`, Tailscale on.
- TV on the LAN: the Jellyfin app, server `http://192.168.68.62:30096`.
- New device without typing a password: Quick Connect (enable it in Dashboard → General).

## Transcoding
CPU only: no GPU is passed through to the worker VM. Most clients direct-play H.264/HEVC, so this is fine to start. If transcodes stutter: pass the host iGPU through to the worker (Proxmox), mount `/dev/dri` into the pod, and enable QSV/VAAPI in Dashboard → Playback. That's its own change.

## Login and Pocket ID
No built-in OIDC. The third-party SSO plugin (9p4/jellyfin-plugin-sso) adds it for the web UI. TV and phone apps still use passwords or Quick Connect. Seerr logs people in with their Jellyfin account, so it follows whatever Jellyfin does.

## Backups
Dashboard → Backups writes a backup into `/config`, which is on the same local disk. That protects against a bad upgrade, not a lost node. The media itself is on TrueNAS. Losing `/config` loses users and watch history, and a rescan rebuilds the rest.

## Gotchas
- Empty library: check the folder is readable by 2001 (`ls -ln /mnt/tank/media/library` on TrueNAS), then Scan All Libraries.
- New episodes don't appear: NFS sends no change events, so set up the Sonarr/Radarr Connect step above (or a scheduled scan).
- OOMKilled during the first scan of a big library: raise `limits.memory` in `deployment.yaml`. The worker is already near its RAM limit, so check Grafana first.
