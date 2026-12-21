# Media stack: what's left to do (Dec 2026)

The *arr stack (#108) and qBittorrent on TrueNAS (#109) are deployed and Jellyfin is up. This is the rest, in order.
Tick it off here; delete this file when every box is ticked. Details live in the app docs linked on each line.

## 1. Storage and ownership
- [ ] Navidrome's music → `library/music`: scale to 0, `mv` on TrueNAS, delete its PVC/PV, merge, Sync (`apps/navidrome.md` → Moving the music).
- [ ] Ownership sweep on TrueNAS: `ls -ln /mnt/tank/media /mnt/tank/media/library`. Every folder `2103 3001`, `drwxrwxr-x` (`platform/nas.md`).
- [ ] Old qBittorrent volume: `kubectl delete pv qbittorrent-downloads-nfs`; then `/data/downloads` on .50 once sizes match TrueNAS (`mv` it aside for a week first).
- [ ] Old Jellyfin leftovers: `kubectl get all,pvc,ingress,configmap,secret,sa -A -l app.kubernetes.io/name=jellyfin` lists nothing.

## 2. qBittorrent
- [ ] `bash scripts/check-vpn.sh --killswitch` all PASS.
- [ ] ipleak.net torrent test shows a Mullvad IP (`apps/qbittorrent.md` → Check it's not leaking).
- [ ] Permanent WebUI password, saved in the password manager.
- [ ] Options → Downloads: Automatic torrent management, save path `/data/torrents`, incomplete `/data/torrents/incomplete`.
- [ ] Options → BitTorrent: seeding limits (e.g. ratio 2 or 14 days → remove).

## 3. Wiring (`apps/arr-stack.md` → Wiring)
- [ ] Prowlarr: 2–3 indexers; Settings → Apps → Sonarr + Radarr; *Sync App Indexers*.
- [ ] Sonarr: root `/data/library/tv`; download client qBittorrent (category `tv`); Connect → Jellyfin.
- [ ] Radarr: root `/data/library/movies`; download client qBittorrent (category `movies`); Connect → Jellyfin.
- [ ] Bazarr: languages + profile, providers, Sonarr + Radarr, **login on**.
- [ ] Jellyfin: libraries, Quick Connect, API key `arr`, a user per person (`apps/jellyfin.md`).
- [ ] Quality profiles from the TRaSH Guides (trash-guides.info).

## 4. Decide
- [ ] Seerr: keep (sync it, `apps/seerr.md`) or drop (delete `kubernetes/apps/media/seerr/`, its Homepage tile and Gatus checks, the `seerr` DB and `homelab/seerr`). Until then its tile and Gatus check stay red.

## 5. Prove it
- [ ] Add one small movie in Radarr → qBittorrent (`check-vpn.sh` still PASS) → imported into `library/movies` as a hardlink (`ls -li` shows the same inode in `torrents/` and `library/`) → plays in Jellyfin → Bazarr subtitle appears.

## Later (not blocking)
- Homepage widgets for Sonarr/Radarr/Prowlarr/Jellyfin: keys into `homelab/homepage` **before** the merge (Homepage auto-syncs).
- Hardware transcoding for Jellyfin (iGPU passthrough to the worker).
- Pocket ID: Jellyfin via the SSO plugin; the *arrs only via forward-auth.
- Lidarr for music (writes `library/music` as `arr`), Recyclarr for the TRaSH profiles, FlareSolverr if a tracker needs it.
