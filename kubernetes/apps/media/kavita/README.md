# Kavita

Reader for manga, comics, ebooks. Manga metadata from folder names and ComicInfo.xml only.

**URLs:** `https://library.williampring.ca` · LAN `http://<node>:30500`

**Storage:** Manga `/library` ← NFS `/data/library` (rw) · Books `/books` ← NFS `/data/books` (ro)

**Auto-sync:** Yes

## Setup
```bash
# NFS box
mkdir -p /data/library/{manga,comics} && chown -R 1000:1000 /data/library
```
Sync in Argo. Server Settings → Libraries: Manga `/library/manga`, Comics `/library/comics`, Books `/books`.

## Manga layout
One folder per series. Suwayomi writes `manga/<Source>/<Series>/` — add the source folder as an extra library root if needed.