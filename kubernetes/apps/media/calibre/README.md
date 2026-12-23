# Calibre (Calibre-Web-Automated)

Ebook library with auto-import. Users in `/config` (local-path, not backed up). Books in NFS.

**URLs:** `https://books.williampring.ca` · Kindle `http://<node>:30083`

**Storage:** Books `/data/books` (NFS) · Ingest `/data/books-ingest` (NFS) · Config `/config` (local-path)

## Setup
```bash
# NFS box
mkdir -p /data/books /data/books-ingest && chown -R 1000:1000 /data/books*
```
Sync in Argo. First boot ~1 min. Login: `admin` / `admin123` (change immediately).

## Usage
- Add books: copy to `/data/books-ingest` (CWA imports, then deletes originals)
- Kindle: Settings → Email (SMTP), add sender to Amazon's approved list