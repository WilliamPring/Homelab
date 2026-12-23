# Seerr

The request page: search a movie or show, press Request, and Seerr sends it to Radarr or Sonarr. `https://requests.williampring.ca` (Tailscale only). Seerr is the merged successor of Overseerr and Jellyseerr.

- Manifests: `kubernetes/apps/media/seerr/`, namespace `media`. Manual sync. Renovate PRs carry `db-migration`.
- Database: Postgres LXC, role + DB `seerr` (`DB_TYPE=postgres`). `/app/config` on local-path holds only `settings.json` and logs.
- Secret: OpenBao `homelab/seerr` → `DB_PASS`.
- Runs as the image's `node` user (1000). It never touches NFS.

## Setup
1. Postgres + OpenBao: `arr-stack.md` → Setup steps 3–4.
2. Jellyfin set up first (`../jellyfin/README.md`).
3. Sync in Argo, open `https://requests.williampring.ca`:
   - Sign in with Jellyfin: URL `http://jellyfin.media.svc.cluster.local:8096`, your Jellyfin admin. That makes it Seerr's admin.
   - Radarr: `radarr.media.svc.cluster.local`, port `7878`, key `bao kv get -field=API_KEY homelab/radarr`, root folder `/data/library/movies`.
   - Sonarr: `sonarr.media.svc.cluster.local`, port `8989`, its key, root folder `/data/library/tv`.
   - Settings → General → Application URL: `https://requests.williampring.ca`.
4. Users: Settings → Users → Import Jellyfin users. Set request limits or auto-approve per user.

## Login and Pocket ID
People sign in with their Jellyfin account, so Seerr follows Jellyfin. Check the Seerr release notes for native OIDC before adding a separate Pocket ID client.

## Gotchas
- Pod crash-loops with a database error: the `seerr` DB or role is missing, or `DB_PASS` is stale.
- Requests sit at "Processing": open the request's Sonarr/Radarr queue. Seerr only hands it over.
- Lost `/app/config`: requests and users are in Postgres. Redo step 3 (the API keys live in `settings.json`).
