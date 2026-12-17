# Calibre (Calibre-Web-Automated)

Ebook library with an auto-import folder. `https://books.williampring.ca` · LAN/Kindle `http://<node-LAN-IP>:30083`

- Manifests: `kubernetes/apps/media/calibre/`, namespace `media`
- Books + `metadata.db`: NFS TrueNAS `tank/media/library/books/calibre`. Drop zone: `tank/media/library/books/ingest`.
- Runs as `media:homelab` (PUID 2001 / PGID 2000). Moved off .50 in Dec 2026: [nas-migration-media.md](../runbooks/nas-migration-media.md).
- `app.db` (users, settings): `/config` on local-path, because SQLite locking over NFS is unreliable. **Not backed up**, but losing it loses no books.
- No secret: users are stored in `app.db`
- Sync stays manual: CWA migrates `app.db` on boot, and rolling back the image doesn't undo that. Merge Renovate PRs by hand.

## Setup
1. On TrueNAS: `mkdir -p /mnt/tank/media/library/books/{calibre,ingest} && chown -R 2001:2000 /mnt/tank/media/library/books`
2. Cloudflare DNS: `books` → master's Tailscale IP, grey cloud.
3. Sync. The first boot takes about a minute.
4. Log in as `admin` / `admin123` and change the password right away.

## Using it
- Add books: copy them into `library/books/ingest` on the NAS. CWA converts and imports them, then deletes the original. Anything left behind failed (usually DRM); check the logs.
- Kindle: Settings → Email (SMTP), then Send to Kindle. Your sender address must be on Amazon's approved personal-document list, or the mail is silently dropped.
- The Kindle browser can't use the Tailscale name, so it uses NodePort 30083.

## Gotchas
- Stuck in `ContainerCreating`: the node lacks `nfs-common`, or the folder doesn't exist on TrueNAS.
- Permission errors: `library/books` isn't owned by `2001:2000`.
- Library empty after the pod moved nodes: `/config` was lost. Point CWA back at `/calibre-library` in Settings.
