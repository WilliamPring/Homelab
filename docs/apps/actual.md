# Actual Budget

Envelope budgeting. `https://actual.williampring.ca` · LAN `http://<node-LAN-IP>:30506`

- Manifests: `kubernetes/apps/apps/actual/`, namespace `apps`
- The server only stores and syncs the budget file. The app itself runs in your browser and keeps working offline.
- Storage: NFS `192.168.68.50:/data/actual`. That folder is your whole financial history.
- No secret in git. You set the server password in the browser on first run, and it's stored hashed in `/data`.

## Setup
1. On the NFS box: `mkdir -p /data/actual && chown -R 1000:1000 /data/actual && chmod -R 775 /data/actual`
2. Cloudflare DNS: `actual` → master's Tailscale IP, grey cloud.
3. Sync in Argo, open the URL, and create the server password. Save it in your password manager.
4. Import from the old server (Settings → Export/Import) or YNAB (importer on the Create budget screen).
5. Leave end-to-end encryption off. If you lose that second password, the backup can't be read.

Phone and desktop apps: point them at the URL. They need Tailscale on.

## Backups
**Nothing backs up `/data/actual` yet.** Actual's own auto-backup lives on the same volume, so it only protects you from your own mistakes.
Do Settings → Export data after every month-end cleanup and keep the zip somewhere else.

## Upgrades
Versions are by date (`26.10.0` = Oct 2026). A new version may migrate the budget file, and an older server may then refuse it. Export before upgrading.

## Gotchas
- CrashLoop "port should be >= 0 and < 65536": `enableServiceLinks: false` must stay in `deployment.yaml`. The Service named `actual` injects `ACTUAL_PORT=tcp://…`, which overrides the app's own `ACTUAL_PORT`.
- Mount errors or can't write: `/data/actual` is missing or not owned by `1000:1000` (`ls -ln /data/actual`).
- Forgot the server password: stop the pod, move `/data/actual/account.sqlite` aside, then start it. The budget is kept; you just re-pair devices.
