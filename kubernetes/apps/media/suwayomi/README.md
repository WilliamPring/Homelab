# Suwayomi (+ Paperback)

Manga source server: runs Mihon extensions, keeps a library, downloads chapters into Kavita's manga folder.
`https://suwayomi.williampring.ca` · LAN `http://192.168.68.62:30456`

- Manifests: `kubernetes/apps/media/suwayomi/`, namespace `media`, on the 32GB worker
- Auto-sync allow-list: merging an image bump deploys it without a Sync click. Not automerged: the pin is a PREVIEW build (plain `vX.Y.Z` tags are previews, `-stable` tags are stable), so read each bump before merging
- Data: H2 DB on local-path. Downloads go to NFS `/data/library/manga/<Source>/<Series>/` (shared with Kavita)
- Login: `AUTH_USERNAME` / `AUTH_PASSWORD` inline in `deployment.yaml` (Basic auth, deliberately inline for now). It's the same login for the WebUI and Paperback.

## Setup
1. Set the credentials in `deployment.yaml`.
2. Cloudflare DNS: `suwayomi` → master's Tailscale IP, grey cloud. Sync; the first start takes 1–2 min.
3. WebUI → Browse → Extensions → install only the sources you read (the Keiyoushi repo is preconfigured via `EXTENSION_STORES`: `…/keiyoushi/extensions/repo/index.pb`).
4. Settings: global update every 12h, auto-download new chapters on, delete after reading off.
5. Kavita: if a source folder shows up as a series, add `/library/manga/<Source>` as its own folder in the Manga library.

## Paperback (iPhone)
1. Install Paperback 0.8.x, then open `https://tahouse.github.io/tachidesk-paperback-ext/` on the phone → Add to Paperback.
2. External Sources → Suwayomi → server URL `https://suwayomi.williampring.ca` (HTTPS required on iOS 18+), auth on, same creds → Test Server.
3. Tailscale must be on. Read each series through one path only (Suwayomi or Kavita) so read state stays consistent.

## Backups
Suwayomi backs itself up daily into its data volume and keeps 14 (Settings → Backup → Restore). The CBZs are on NFS.

## Gotchas
- Hand-copied manga isn't visible in Suwayomi. Read it in Kavita.
- Every extension says **obsolete**: Suwayomi can't reach its extension repo. Check the `EXTENSION_STORES` URL still
  answers 200 (`curl -sI <url>`); Keiyoushi moved `index.min.json` → `index.pb` on 2026-12-16. A single obsolete one = that
  source was dropped from the repo; uninstall it.
- 401 / login loop: wrong creds, or `AUTH_MODE` was changed in the UI. The env value resets it on restart.
- Source gives 403 (Cloudflare): add a Byparr Deployment (`ghcr.io/thephaseless/byparr`, port 8191) and set `FLARESOLVERR_ENABLED=true`, `FLARESOLVERR_URL=http://suwayomi-byparr:8191`. It uses about 1 GB RAM.
- Sync error "PV spec is immutable": sync with Prune. Files are on NFS, so nothing is lost.
- Downloads not in Kavita: run a Kavita scan. Chapters are only zipped once they finish downloading.
