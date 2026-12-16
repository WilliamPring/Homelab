# Moving Immich's photos to TrueNAS

From `192.168.68.50:/data/images` to `192.168.68.106:/mnt/tank/photos/immich`.

The database doesn't need touching. Immich stores paths as they look inside the container, and the
mount path inside the container stays the same; only the NFS server behind it changes.

Both Argo apps are manual sync, so merging the PR does nothing on its own. Syncing `immich-prereqs`
before step 3 of the cutover just fails, because a PV's NFS server can't be edited. Don't use
Replace/Force on it.

## 1. TrueNAS setup

- Group `homelab` (GID 2000). User `immich` (UID 2101, primary group `homelab`, no password/SMB).
  Add `will` to `homelab`. TrueNAS won't let you change an ID later, so check with `id immich`.
- Datasets `tank/photos` (Generic, encrypted, record size 1M, atime off) and `tank/photos/immich`
  (4 TiB quota, owner `immich:homelab`, 750).
- NFS share on `/mnt/tank/photos/immich`, hosts .62, .63 and .50 (for the copy). Set Maproot user and
  group to `root`, since Immich runs as root and would otherwise be squashed to `nobody`.
- Snapshot tasks on `photos`, recursive: hourly/2 days, daily/30 days, weekly/6 months.
- Test from the worker:
  ```bash
  showmount -e 192.168.68.106
  sudo mount -t nfs 192.168.68.106:/mnt/tank/photos/immich /mnt && sudo touch /mnt/t && sudo rm /mnt/t
  sudo umount /mnt
  ```

## 2. First copy

Run this inside the file server (.50). It's a privileged LXC, so it can mount NFS. If the mount is
refused, run `pct set <ctid> -features mount=nfs` on Proxmox and restart the container.

```bash
apk add nfs-utils rsync tmux
mkdir -p /mnt/nas-immich
mount -t nfs 192.168.68.106:/mnt/tank/photos/immich /mnt/nas-immich
tmux new -s immich
rsync -aH --info=progress2 --chown=2101:2000 --chmod=D750,F640 /data/images/ /mnt/nas-immich/
```

Keep the trailing slashes. Immich keeps running while this goes. When it's done, the sizes should
roughly match and every Immich folder should still have its hidden `.immich` file:

```bash
du -sh /data/images /mnt/nas-immich
find /mnt/nas-immich -maxdepth 2 -name .immich
```

## 3. Cutover (~15 min down)

```bash
kubectl -n media scale deploy immich-server immich-machine-learning --replicas=0

# on .50: catch up on anything added since the first copy
rsync -aH --delete --info=progress2 --chown=2101:2000 --chmod=D750,F640 /data/images/ /mnt/nas-immich/

kubectl -n media delete pvc immich-library
kubectl delete pv immich-library-nfs      # Retain: the files stay on both servers
```

Merge the PR, then sync `immich-prereqs` and then `immich` in Argo.

## 4. Check it

- `kubectl get pv immich-library-nfs -o jsonpath='{.spec.nfs.server}'` says `192.168.68.106`.
- Old photos open full-size and old videos play.
- Upload a photo from the phone, then find it on the NAS and not on .50:
  `find /mnt/tank/photos/immich -newermt "-10 minutes" -type f` on TrueNAS.

Grey thumbnails or missing files mean the copy is incomplete, so run the rsync again. Upload errors
(`EACCES`) mean Maproot isn't root.

When it's working, `umount /mnt/nas-immich` on .50 and take .50 off the share's hosts.

**Rollback:** scale to 0, delete the PVC and PV, revert the commit, sync. Nothing on .50 was changed.

## Later

- Run Immich as 2101 and clear Maproot (separate PR). The files are already owned by 2101.
- Delete `/data/images` on .50 after a few weeks.
