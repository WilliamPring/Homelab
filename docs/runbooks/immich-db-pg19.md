# Immich's database: Postgres 16 → 19

Moves Immich's database from the Postgres 16 LXC (`immich-db`, `192.168.68.9`) to a new Postgres 19 LXC
(`immich-db-pg19`, `192.168.68.10`), with VectorChord 0.4.3 → 1.5.0 at the same time. It's the same shape as the
first move (`docs/runbooks/immich-db-lxc.md`), and that runbook still covers day 2: **build** (no downtime),
**cutover** (a 15–30 min window, Immich down), **cleanup** (a week or two later).

| | |
|---|---|
| Why now | Immich v4 recommends Postgres 19 and plans to deprecate versions below 18 in v5. 16 works on v4, so this isn't urgent. |
| Why a new LXC | The old one stays untouched, so the rollback is to point Immich back at it. Never upgrade a major in place. |
| New LXC | `immich-db-pg19` on pve-b, `192.168.68.10`, the same size as the old one: `opentofu/proxmox/guests.tf` → `immich_db_pg19` |
| Inside it | `scripts/immich-db-lxc-setup.sh`, now Postgres 19 (PGDG), pgvector, VectorChord 1.5.0 from `pgsty/vchord` |
| Same as before | role and database `immich`, the password in OpenBao `homelab/immich` → `DB_PASSWORD` (unchanged), clients `.62` / `.63` only |
| Two PRs | This one (the guest, the script, this runbook) is merged first and changes nothing for Immich. The **cutover PR** points Immich and Gatus at `.10`: merge it only at step 9. |

**VectorChord now comes from `pgsty/vchord`.** `tensorchord/VectorChord`'s releases stopped at 1.1.1, with no
Postgres 19 build. `pgsty/vchord` is where Immich's own Postgres images get it (`immich-app/base-images`,
`postgres/versions.yaml`), and the script still checks the `.deb` against a pinned sha256.

**The vector indexes are rebuilt, not restored.** Immich's own major-upgrade image drops VectorChord before the
upgrade and rebuilds `clip_index` and `face_index` when Immich next connects. The restore below does the same: it
leaves those two indexes out. The embeddings are pgvector columns and come across as usual. So the first Immich
start on the new LXC takes a little longer.

## Before you start
- Immich v4 has run cleanly for a few days. Don't do this in the same window as an Immich upgrade: two one-way
  changes at once make a failure impossible to place.
- The last nightly Immich dump (`backups/` in the library on TrueNAS) is from last night.
- pve-b has about 4 GB of RAM free for a second LXC: `free -g` on pve-b.

Variables used below, on your machine:
```bash
PVE_B=192.168.68.89     # or .11: what the first runbook used
CT_OLD=<vmid>           # immich-db, from `pct list` on pve-b
```

## Part 1: build (Immich keeps running on the old LXC)

### 1. The IP
`192.168.68.10` must be free (`ping -c2 192.168.68.10` gets no answer, and it's not in the router's client list).
Then **reserve or exclude it on the router**. Picking a different one? Change it in `guests.tf` and in the cutover
PR now.

### 2. Settings a dump doesn't carry
On the old LXC:
```bash
ssh root@$PVE_B "pct exec $CT_OLD -- runuser -u postgres -- psql -d immich \
  -c 'SELECT pg_size_pretty(pg_database_size(current_database()))' -c 'SELECT * FROM pg_db_role_setting' -c '\dx'"
```
- Size: the 32 GB disk must hold it about three times over (data, the dump, WAL).
- `pg_db_role_setting`: note any rows. They get repeated on the new LXC after the restore (step 8).
- `\dx`: expect `vchord 0.4.3`, `vector`, `cube`, `earthdistance` (maybe `pg_trgm`, `unaccent`, `uuid-ossp`).

### 3. Create the LXC
The Debian 13 template is already on pve-b from the first move (`pveam list local`).
```bash
source scripts/tofu-env.sh proxmox
make tofu-plan  MOD=proxmox   # expect exactly: 1 to add (immich_db_pg19), 0 to change, 0 to destroy
make tofu-apply MOD=proxmox
```
On pve-b, `pct list` shows `immich-db-pg19` running:
```bash
CT_NEW=<vmid of immich-db-pg19>
```

### 4. Postgres 19 inside it
From the repo root:
```bash
scp scripts/immich-db-lxc-setup.sh root@$PVE_B:/root/
ssh root@$PVE_B "pct push $CT_NEW /root/immich-db-lxc-setup.sh /root/immich-db-lxc-setup.sh --perms 0755"
ssh -t root@$PVE_B "pct enter $CT_NEW"
# now inside the new LXC:
/root/immich-db-lxc-setup.sh install     # paste DB_PASSWORD when asked (bao kv get -field=DB_PASSWORD homelab/immich)
```
It ends with `vchord 1.5.0` among the available extensions, `✅ install done`, and Postgres listening on
`0.0.0.0:5432`. Don't push this copy of the script into the **old** LXC: it is for Postgres 19 and refuses to run
on a 16 cluster. The old LXC keeps the copy it has.

### 5. Can the cluster reach it?
```bash
kubectl -n media run pgcheck --rm -it --restart=Never --image=postgres:19-alpine -- \
  psql -h 192.168.68.10 -U immich -d immich -c 'SELECT version()'     # asks for the password
```
`PostgreSQL 19.x` means the route and `pg_hba.conf` are right.

## Part 2: cutover (Immich down, about 15–30 min)
The cutover PR is ready but **not merged**. Merge it at step 9, not earlier: once it's merged, any sync of `immich`
points Immich at `.10`.

### 6. Stop Immich
```bash
kubectl -n media scale deploy immich-server immich-machine-learning --replicas=0
kubectl -n media get deploy immich-server immich-machine-learning      # 0/0
ssh root@$PVE_B "pct exec $CT_OLD -- runuser -u postgres -- psql -d immich -Atc \
  \"SELECT count(*) FROM pg_stat_activity WHERE datname = 'immich' AND pid <> pg_backend_pid()\""   # 0
```
Nothing below writes to the old LXC, so it needs no snapshot: it *is* the rollback.

### 7. Dump the old database and count its rows
Everything stays on pve-b: the dump never leaves the Proxmox host.
```bash
D=immich-pg16-$(date +%F).dump
ssh root@$PVE_B "pct exec $CT_OLD -- runuser -u postgres -- pg_dump -Fc -d immich -f /var/tmp/immich.dump \
  && pct pull $CT_OLD /var/tmp/immich.dump /root/$D && ls -lh /root/$D"                       # not empty
ssh root@$PVE_B "pct exec $CT_OLD -- /root/immich-db-lxc-setup.sh counts" > counts-old.txt
```
`counts` runs the old LXC's own copy of the script.

### 8. Restore into the new LXC
```bash
ssh root@$PVE_B "pct push $CT_NEW /root/$D /var/tmp/immich.dump \
  && pct exec $CT_NEW -- /root/immich-db-lxc-setup.sh restore /var/tmp/immich.dump"
ssh root@$PVE_B "pct exec $CT_NEW -- /root/immich-db-lxc-setup.sh counts" > counts-new.txt
diff counts-old.txt counts-new.txt && echo "✅ same rows"
```
The restore prints `skipping the vector indexes clip_index and face_index (Immich rebuilds them)`. It runs in one
transaction and refuses a database that already has tables. A failure leaves it empty: fix the cause, run it again.
If step 2 found rows in `pg_db_role_setting`, repeat them now (`pct enter $CT_NEW`,
`runuser -u postgres -- psql -d immich`, `ALTER DATABASE immich SET …;`).

### 9. Merge the cutover PR, then sync
1. **`immich`: Sync.** It picks up `DB_HOSTNAME: "192.168.68.10"`, and the replicas come back (the sync undoes step
   6's scale-down). Still `0/0`? Scale both back with `--replicas=1`.
2. **`gatus`: Sync.** The *Immich Postgres* check now points at `192.168.68.10:5432`.

Nothing changes in `immich-prereqs`: the password and the ExternalSecret are the same.

### 10. Verify
```bash
kubectl -n media logs deploy/immich-server -f      # Reindexed clip_index, Reindexed face_index, No schema drift detected
ssh root@$PVE_B "pct exec $CT_NEW -- runuser -u postgres -- psql -d immich -Atc \
  \"SELECT client_addr, count(*) FROM pg_stat_activity WHERE datname = 'immich' GROUP BY 1\""   # 192.168.68.62
ssh root@$PVE_B "pct exec $CT_NEW -- runuser -u postgres -- psql -d immich -c '\dx' -c '\di+ (clip|face)_index'"
```
`\dx` shows `vchord 1.5.0`, and the second query lists both indexes again. The server restarting during the reindex
is a red flag: check the log for the reason before anything else.

In the browser, each of these touches a different extension:
- log in and open an album;
- smart search for something (CLIP vectors, `vchord`);
- open **People** (face vectors);
- open the **Map** (`earthdistance`).

Then upload a photo from the phone. Gatus *Immich Postgres* should be green.

### Rollback (same day, before new uploads matter)
The old LXC was never touched, so:
1. Scale Immich to 0 (step 6).
2. Argo → `immich` → **History and Rollback** → the previous revision. Same for `gatus`.
3. Revert the cutover PR so git matches.

Immich is back on Postgres 16 at `.9`. Anything written to `.10` after step 9 isn't there: the photo files stay in
the library, so re-upload them from the phone.

## Part 3: cleanup (a week or two later)
Wait for at least one nightly Immich dump from the new database: its file name ends in `-pg19.x.sql.gz`. Then one PR:
- **Remove the old LXC from OpenTofu.** `protection` and `prevent_destroy` both guard it, on purpose:
  1. On pve-b: `pct stop $CT_OLD && pct set $CT_OLD --protection 0`.
  2. Delete the `immich_db` resource block from `guests.tf` (and its comment).
  3. `make tofu-plan MOD=proxmox`: expect exactly `1 to destroy` (`immich_db`), then apply.
- Release `192.168.68.9` on the router.
- Delete the dumps: `/root/immich-pg16-*.dump` on pve-b and `/var/tmp/immich.dump` in the new LXC. They hold all of
  Immich's metadata: locations, faces, albums. Also delete `counts-old.txt` and `counts-new.txt`.
