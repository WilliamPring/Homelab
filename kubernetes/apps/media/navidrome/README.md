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
## Metadata audit (weekly, read-only)
`audit-cronjob.yaml` runs `audit.py` every Sunday 06:00. It reads the library through the Subsonic API as the
non-admin user `audit`, mounts no music, and changes nothing. It flags albums with:
- no album artist / title, no year, no genre, no MusicBrainz id, no cover art (Navidrome's placeholder);
- track numbers missing, duplicated or with gaps (per disc);
- tracks that disagree on year or album artist, and one album split in two by inconsistent tags.

**Setup, once:**
1. Navidrome → Settings → Users → add `audit`, NOT admin, password from `openssl rand -base64 24`.
2. `bao kv put homelab/navidrome AUDIT_PASSWORD=<that password>`. Before the Sync: ESO writes nothing until the key exists.
3. Sync `navidrome` in Argo.

**Read the report:** Grafana → App logs → app `navidrome-audit`, or run it now:
```bash
kubectl -n media create job --from=cronjob/navidrome-audit audit-now
kubectl -n media logs -f job/audit-now
```
A one-line summary goes to Bark (group `audit`, silent) once the inline device key is filled in. A failed run
(wrong password, Navidrome down) is a failed Job, which the default `KubeJobFailed` alert sends to Bark.

What it can't tell you: whether a tag is *correct*. For that, compare against MusicBrainz in Lidarr
(artist → Preview Retag).
