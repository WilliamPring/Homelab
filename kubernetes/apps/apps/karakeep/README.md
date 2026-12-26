# Karakeep

Bookmarks with archived copies. One pod, three containers (karakeep, chrome, meilisearch).

**URLs:** `https://karakeep.williampring.ca` · LAN `http://<node>:30300`

**Storage:** DB + pages NFS TrueNAS `tank/data/karakeep` at `/mnt/tank/data/karakeep` (precious) · Search index local-path `/meili_data` (rebuildable)

**Secrets:** OpenBao `homelab/karakeep` → `NEXTAUTH_SECRET`, `MEILI_MASTER_KEY` (both containers use same key)

**Auto-sync:** Yes — add OpenBao keys before merging.

## Setup
```bash
# TrueNAS: see "Move to TrueNAS" steps 1-2 for the user, dataset and share.

# Generate secrets
openssl rand -base64 36                    # NEXTAUTH_SECRET
openssl rand -base64 36 | tr -dc 'A-Za-z0-9'  # MEILI_MASTER_KEY
```
Add both to OpenBao `homelab/karakeep`, sync in Argo, create admin account.

## Close signups
Add `DISABLE_SIGNUPS: "true"` to karakeep container env.

**Runs as:** `karakeep` 2203:2203 (TrueNAS user + its own group, dataset mode 750).

## Move to TrueNAS (from .50, Dec 2026)
Karakeep **auto-syncs**, so do the cutover BEFORE merging the PR that changes `storage.yaml`.
A PV's `nfs` block is immutable, so a sync against the old PV fails instead of moving anything.

1. **TrueNAS, group + user:** Credentials → Groups → Add `karakeep`, **GID 2203**. Then Users → Add
   `karakeep`, **UID 2203**, primary group `karakeep` (untick "create new primary group"),
   no home, no shell, no SMB.
2. **TrueNAS, dataset + share:** create `tank/data/karakeep` (Generic preset), owner `karakeep:karakeep`,
   mode 750. Add an NFS share for `/mnt/tank/data/karakeep`: hosts = both k3s nodes (`.63`, `.62`),
   Maproot/Mapall blank.
3. **Pre-seed while it runs** (TrueNAS shell, as root; pulls from the old server):
   ```bash
   rsync -aH --numeric-ids root@192.168.68.50:/data/karakeep/ /mnt/tank/data/karakeep/
   ```
4. **Stop it** (no selfHeal, so it stays at 0 until the next sync):
   ```bash
   sudo k3s kubectl -n apps scale deploy karakeep --replicas=0
   sudo k3s kubectl -n apps get pods -l app=karakeep       # wait until none
   ```
5. **Final copy + ownership** (TrueNAS shell):
   ```bash
   rsync -aH --numeric-ids --delete root@192.168.68.50:/data/karakeep/ /mnt/tank/data/karakeep/
   chown -R 2203:2203 /mnt/tank/data/karakeep && chmod -R u=rwX,g=rX,o= /mnt/tank/data/karakeep
   ```
6. **Drop the old claim** (Retain: the data on .50 is untouched):
   ```bash
   sudo k3s kubectl -n apps delete pvc karakeep-data
   sudo k3s kubectl delete pv karakeep-data-nfs
   ```
7. **Merge the PR.** Auto-sync recreates the PV/PVC on TrueNAS and scales the Deployment back to 1.
   Check: log in, open an old bookmark's archived copy, save a new one.
8. **Rollback:** scale to 0, delete PVC + PV, revert the PR. The old files on .50 were never changed.
9. Once happy (a week or so): delete `/data/karakeep` on .50.
   The search index (local-path) is untouched. If search looks empty, Admin → re-index.

