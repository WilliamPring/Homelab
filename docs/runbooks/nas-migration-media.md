# NAS migration, phase 2: books + manga → TrueNAS

Moves Kavita, Suwayomi and Calibre (plus Homepage's disk widget) from the old file server
`192.168.68.50` to TrueNAS `192.168.68.106`, dataset `tank/media`. qBittorrent is NOT part of this
phase: it moves together with the *arr stack.

**The rule: a straight copy.** No renames, and the paths inside the containers stay the same. Kavita
stores `/library/...` and `/books` in its DB, and Calibre's `metadata.db` stores book paths relative
to the library root. If either changes, Kavita treats every series as new (reading progress and the
Kindle's KOReader sync history are lost) and Calibre loses its books. Clean up names later, inside CWA
or Kavita, as a separate step.

| Old (.50) | New (TrueNAS) | Container path (unchanged) |
|---|---|---|
| `/data/library` | `/mnt/tank/media/library` | Kavita `/library` |
| `/data/library/manga` | `/mnt/tank/media/library/manga` | Suwayomi `.../Tachidesk/downloads` |
| `/data/books` | `/mnt/tank/media/library/books/calibre` | CWA `/calibre-library`, Kavita `/books` (RO) |
| `/data/books-ingest` | `/mnt/tank/media/library/books/ingest` | CWA `/cwa-book-ingest` |

Identity changes with the move: everything under `tank/media` becomes `media:homelab` (2001:2000),
dirs `2775` (setgid keeps new files in group `homelab`), files `664`. The manifests now run all three
apps as 2001:2000.

## 0. Before you start
- On TrueNAS: user `media` (uid 2001, primary group `homelab` gid 2000) exists. Dataset `tank/media`
  exists. NFS share on `/mnt/tank/media`, hosts = the k3s node IPs, maproot/mapall blank.
- From a k3s node: `showmount -e 192.168.68.106` lists `/mnt/tank/media`.
- On .50: `ls /data/library` has no `books` folder (the new layout puts `books/` under `library/`).
- Kavita backup: Settings → Server → Backup now (or copy the `kavita-config` volume).
- Note a few things to compare later: Kavita series count per library, CWA book count, and one book
  with reading progress on the Kindle.

## 1. Pre-copy (apps keep running)
On TrueNAS, as root (pulls from .50):
```sh
mkdir -p /mnt/tank/media/library/books/calibre /mnt/tank/media/library/books/ingest
rsync -aH --numeric-ids --info=progress2 root@192.168.68.50:/data/library/      /mnt/tank/media/library/
rsync -aH --numeric-ids --info=progress2 root@192.168.68.50:/data/books/        /mnt/tank/media/library/books/calibre/
rsync -aH --numeric-ids --info=progress2 root@192.168.68.50:/data/books-ingest/ /mnt/tank/media/library/books/ingest/
```
Re-run as often as you like; each pass only copies what changed.

## 2. Cut over
```sh
# Stop all three (Kavita mounts calibre-books, so all must be down before the PVCs can go).
kubectl -n media scale deploy kavita suwayomi calibre --replicas=0
kubectl -n media get pods -l 'app in (kavita,suwayomi,calibre)'     # wait until none are left

# Final copy, now that nothing writes. --delete so removals on .50 since the pre-copy carry over.
#   (on TrueNAS)
rsync -aH --numeric-ids --delete root@192.168.68.50:/data/library/      /mnt/tank/media/library/ --exclude=/books/
rsync -aH --numeric-ids --delete root@192.168.68.50:/data/books/        /mnt/tank/media/library/books/calibre/
rsync -aH --numeric-ids --delete root@192.168.68.50:/data/books-ingest/ /mnt/tank/media/library/books/ingest/

# Ownership + modes (on TrueNAS)
chown -R 2001:2000 /mnt/tank/media/library
find /mnt/tank/media/library -type d -exec chmod 2775 {} +
find /mnt/tank/media/library -type f -exec chmod 664 {} +

# Suwayomi's local-path data volume: fsGroup does not apply to local-path, so chown it by hand.
kubectl get pv "$(kubectl -n media get pvc suwayomi-data -o jsonpath='{.spec.volumeName}')" \
  -o jsonpath='{.spec.hostPath.path}{.spec.local.path}{"\n"}'
#   → on that node (k3s-worker-01):  sudo chown -R 2001:2000 <that path>
# Kavita and CWA chown their own /config on start (LSIO-style PUID/PGID), nothing to do there.

# PV nfs specs are immutable: delete the static PVCs + PVs (Retain — no data is touched).
kubectl -n media delete pvc kavita-library suwayomi-downloads calibre-books calibre-ingest
kubectl delete pv kavita-library-nfs suwayomi-downloads-nfs calibre-books-nfs calibre-ingest-nfs
```

## 3. Merge and sync
1. Merge the PR. Kavita and Suwayomi are on the auto-sync allow-list, so Argo applies them on its own.
   Argo has no selfHeal/prune, so nothing recreated the deleted PVs in the meantime.
2. Sync **calibre** by hand in Argo (it owns `calibre-books`, which Kavita waits on).
3. Sync **homepage** by hand (disk widget now measures `tank/media`).
4. `kubectl -n media get pvc` → all `Bound`. `kubectl -n media get pods` → all `Running`, ready.

## 4. Check
- `kubectl -n media exec deploy/kavita -- ls -ln /library/manga | head` shows uid 2001, gid 2000.
- Kavita: run Library → Scan. Series counts match step 0 and nothing shows as newly added.
- CWA opens its library without asking for a path, book count matches.
- Drop a test EPUB into `library/books/ingest`: CWA imports it, and it shows up in Kavita's Book library.
- Suwayomi: download one chapter, check it lands in `/mnt/tank/media/library/manga/<Source>/<Series>/`.
- Kindle (KOReader): open a book through Kavita OPDS; progress is still there and syncs.
- Homepage's NAS tile shows the pool's size.

## Rollback
Leave .50 untouched for a week or two. To go back: scale the three apps to 0, delete the same
PVCs + PVs, revert the PR, sync. On .50 the files are still owned 1000:1000, so revert the uid change
with it (it is in the same PR), and chown Suwayomi's local-path volume back to 1000:1000. Anything written to TrueNAS after the cutover has to be copied back.

## After
- `.50:/data/library`, `/data/books`, `/data/books-ingest` can be deleted once everything checks out.
- Next phase: qBittorrent + the *arr stack onto `tank/media/torrents`.
