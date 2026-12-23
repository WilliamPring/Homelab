# Navidrome

Music streaming (Subsonic API). Music on NFS (read-only), DB on local-path.

**URL:** `https://music.williampring.ca` (Tailscale only)

**Storage:** Music NFS `/mnt/tank/media/library/music` (ro) · DB local-path `navidrome-data`

**Runs as:** `media` (2001:2000)

## Setup
```bash
# TrueNAS
mkdir -p /mnt/tank/media/library/music && chown 2001:2000 /mnt/tank/media/library/music
# Copy music: one folder per artist, one per album
```
Sync in Argo, open URL, create admin. First scan starts automatically.

## iPhone
Any Subsonic client. Server `https://music.williampring.ca` + username/password. Amperfy (free) or play:Sub (paid).

## Scanning
Rescans every hour (`ND_SCANNER_SCHEDULE`). Quick scan in UI for immediate updates.