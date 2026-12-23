# Suwayomi (+ Paperback)

Manga source server. Downloads chapters into Kavita's manga folder. Runs Mihon extensions.

**URLs:** `https://suwayomi.williampring.ca` · LAN `http://192.168.68.62:30456`

**Storage:** DB local-path (H2) · Downloads NFS `/data/library/manga/<Source>/<Series>/`

**Login:** `AUTH_USERNAME` / `AUTH_PASSWORD` in `deployment.yaml` (same for WebUI + Paperback)

**Auto-sync:** Yes, but NOT automerged (preview builds)

## Setup
1. Set credentials in `deployment.yaml`
2. Sync in Argo (first start ~1–2 min)
3. WebUI → Browse → Extensions → install sources
4. Settings: global update 12h, auto-download new chapters on

## Paperback (iPhone)
1. Install Paperback 0.8.x
2. Add extension: `https://tahouse.github.io/tachidesk-paperback-ext/`
3. External Sources → Suwayomi → server URL `https://suwayomi.williampring.ca` + same creds