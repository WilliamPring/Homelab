# Navidrome

Music streaming server (Subsonic API). `https://music.williampring.ca` (Tailscale only, no NodePort).

- Manifests: `kubernetes/apps/media/navidrome/`, namespace `media`. Manual sync (not on the auto-sync allow-list). Renovate PRs carry the `db-migration` label.
- Music: NFS **read-only** from TrueNAS `/mnt/tank/media/library/music`. Navidrome never changes your files.
- State: SQLite + caches on local-path (`navidrome-data`). Not NFS: SQLite locking breaks on network filesystems.
- Runs as uid 2102 (its own) with the media group **3001**. `tank/media` is owned by `arr` (2103:3001), mode 775, so Navidrome reads through the group. See `docs/platform/nas.md`.
- No secret. Logins are Navidrome's own users. No native OIDC, so it isn't behind Pocket ID (see Login below).

## Setup
1. TrueNAS (once): `mkdir -p /mnt/tank/media/library/music && chown 2103:3001 /mnt/tank/media/library/music && chmod 775 /mnt/tank/media/library/music`. Then copy music in: one folder per artist, one per album inside it.
2. Cloudflare DNS: `music` → master's Tailscale IP, grey cloud.
3. Sync in Argo. **Open `https://music.williampring.ca` right away**: the first visitor creates the admin account.
4. The first scan starts on its own. Large libraries take a while. Progress is in the UI (top-right activity icon).

## iPhone
Any Subsonic client. Server `https://music.williampring.ca`, your Navidrome username and password. Tailscale must be on.
- **Amperfy** (free, open source): offline downloads, CarPlay. Start here.
- **play:Sub** or **Narjo** (paid) for more polish. Playlists, stars and play counts live on the server, so they follow you between apps.
- Download albums in the app for flights or when Tailscale is off.

## Scanning
The file watcher is off (`ND_SCANNER_WATCHERWAIT=0`): NFS doesn't send change events for files written by another machine. Navidrome rescans every hour (`ND_SCANNER_SCHEDULE`). For a new album now: UI → activity icon → Quick scan.

## Login (Pocket ID)
Navidrome has no OIDC. The only way to put it behind Pocket ID is Traefik forward-auth plus Navidrome's reverse-proxy header login (`ND_EXTAUTH_TRUSTEDSOURCES`, `ND_EXTAUTH_USERHEADER`). That covers the web UI only: Subsonic apps still log in with Navidrome's own password. Not done; revisit when Pocket ID is live.

## Backups
Navidrome copies its DB daily to `/data/backup` and keeps 7 (`ND_BACKUP_*`). That's on the same local disk, so it protects against a bad upgrade, not a lost node. The music itself is on TrueNAS. Losing the DB only loses playlists, stars and play counts: a rescan rebuilds the library.

## Moving the music to `library/music` (Dec 2026, once)
The music first lived at `/mnt/tank/media/music`; it belongs in `library/` with everything else. A PV's NFS path can't be changed in place, so:
1. Argo → navidrome → scale the Deployment to 0 (or `kubectl -n media scale deploy/navidrome --replicas=0`).
2. TrueNAS: `mv /mnt/tank/media/music /mnt/tank/media/library/music && chown -R 2103:3001 /mnt/tank/media/library/music && chmod -R u+rwX,g+rX /mnt/tank/media/library/music`. Same dataset: instant, nothing is copied.
3. `kubectl -n media delete pvc navidrome-music && kubectl delete pv navidrome-music-nfs`. Only the claim on the music; `navidrome-data` (DB, playlists, stars) is untouched, and the PV is `Retain`, so no file is deleted.
4. Merge, then Sync navidrome: Argo recreates the PV/PVC with the new path and the pod at 1 replica. Run a Quick scan; tracks keep their play counts because the paths inside the library are unchanged.

## Gotchas
- Empty library: check the folder exists and is readable by group 3001 (`ls -ln /mnt/tank/media/library/music` on TrueNAS: `2103 3001`, `drwxrwxr-x`), then run a full scan.
- Pod exits with "EnforceNonRootUser is enabled": the securityContext was removed. Keep `runAsUser: 2102`.
- Share links point at the wrong host: `ND_BASEURL` must match the Ingress hostname.
