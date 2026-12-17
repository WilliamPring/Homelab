# Kavita

Reader for manga, comics and ebooks. `https://library.williampring.ca` · LAN `http://<node-ip>:30500`

- Manifests: `kubernetes/apps/media/kavita/`, namespace `media`. On the auto-sync allow-list.
- `/library` ← NFS TrueNAS `tank/media/library` (manga, comics). `/books` ← `tank/media/library/books/calibre`, read-only. CWA owns that folder ([calibre.md](calibre.md)).
- Runs as `media:homelab` (2001:2000), which owns `tank/media`. Moved off .50 in Dec 2026: [nas-migration-media.md](../runbooks/nas-migration-media.md).
- Never change the container paths (`/library/...`, `/books`): Kavita's DB stores them, and a change makes every series new (progress and KOReader sync lost).
- State is on local-path. A rebuild only loses reading progress; a rescan brings back everything else.
- Manga metadata comes from folder names and `ComicInfo.xml` only (Komf was removed Nov 2026).

## Setup
1. On TrueNAS: `mkdir -p /mnt/tank/media/library/manga /mnt/tank/media/library/comics && chown -R 2001:2000 /mnt/tank/media/library`
2. Server Settings → Libraries: Manga → `/library/manga`, Comics → `/library/comics`, Books (type Book) → `/books`.

Manga layout: one folder per series, named by the common English title, files inside it, nothing loose at the root.
Suwayomi writes `manga/<Source>/<Series>/`. If a source folder shows up as a series, add `/library/manga/<Source>` as an extra folder.

## Gotchas
- New manga is missing: run Library → Scan, or check the one-folder-per-series rule.
- Books show odd titles: the EPUB has no metadata. Fix it in CWA.
- Can't see `/books`: the `calibre-books` PVC (owned by the calibre app) must be Bound.
- Upgrades migrate the DB on start. Snapshot the worker first if the release notes mention a migration.
