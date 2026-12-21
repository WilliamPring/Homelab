# Jellyfin

Movie and TV server for what Sonarr and Radarr bring in. `https://jellyfin.williampring.ca` (Tailscale), `http://192.168.68.62:30096` (LAN, for TVs without Tailscale).

- Manifests: `kubernetes/apps/media/jellyfin/`, namespace `media`, on the 32GB worker. Manual sync. Renovate PRs carry `db-migration`.
- Library: NFS **read-only** from TrueNAS `/mnt/tank/media/library`, mounted at `/data/library`: the same paths Sonarr and Radarr use.
- State: SQLite, metadata and artwork on local-path (`jellyfin-config`, 20Gi). Not NFS: SQLite locking breaks on network filesystems. Transcodes and image cache go to an `emptyDir` (`/cache`).
- Runs as `arr` (2103:3001). See `docs/platform/nas.md`. No secret: users are Jellyfin's own.

## Setup
1. The TrueNAS folders from `arr-stack.md` → Setup step 1.
2. Sync in Argo. **Open `https://jellyfin.williampring.ca` right away**: the first visitor runs the wizard and creates the admin.
3. Libraries (the server name is just a label):

   | Display name | Content type | Folder |
   |---|---|---|
   | Movies | Movies | `/data/library/movies` |
   | TV Shows | Shows | `/data/library/tv` |

   In each: real-time monitoring **off** (NFS sends no events), Nfo saver **off** and *Save artwork into media folders*
   **off** (read-only mount; Jellyfin keeps them in `/config`), trickplay and chapter images **off** (CPU-only box),
   subtitle downloads empty (Bazarr does it). Music stays in Navidrome.
4. Dashboard → General → enable **Quick Connect**; Dashboard → API Keys → add `arr` for step 6.
5. Dashboard → Networking: leave the published URL alone. It comes from `JELLYFIN_PublishedServerUrl`.
6. So Sonarr/Radarr can trigger a library refresh: in Sonarr/Radarr → Settings → Connect → Emby/Jellyfin: host `jellyfin.media.svc.cluster.local`, port `8096`, the `arr` key, *Update Library* on.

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
- Empty library: check the folder is `2103 3001` and group-readable (`ls -ln /mnt/tank/media/library` on TrueNAS; `docs/platform/nas.md`), then Scan All Libraries.
- New episodes don't appear: NFS sends no change events, so set up the Sonarr/Radarr Connect step above (or a scheduled scan).
- Site can't be reached but the pod is Ready: `kubectl -n media describe svc jellyfin`. `Endpoints: <none>` with a
  selector beyond `app=jellyfin` = a Service left by the old hand-made install (Dec 2026). Delete it and Sync.
  Same family: a `jellyfin-config` PVC pointing at hostPath `/mnt/media`, a Deployment with an immutable selector.
- Works on the phone, not on a computer: that computer isn't on the tailnet. A corporate VPN that owns `100.64.0.0/10`
  (check `route -n get <tailscale-ip>`) swallows the traffic even with DNS right. Use a personal device, or the
  LAN NodePort at home.
- OOMKilled during the first scan of a big library: raise `limits.memory` in `deployment.yaml`. The worker is already near its RAM limit, so check Grafana first.
