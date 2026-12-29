# Immich's Postgres on its own LXC

Moves Immich's database off the worker's local-path PVC (`immich-prereqs/postgres.yaml`) onto a dedicated Debian 13
LXC on Proxmox, built by OpenTofu. Three parts: **build** (no downtime, Immich untouched), **cutover** (a 15–30 min
window, Immich down), **cleanup** (a week later). Then **day 2**: upgrades, backups, disaster recovery.

| | |
|---|---|
| LXC | `immich-db-pg19` on pve-b, `192.168.68.10` (since the Postgres 19 move: `immich-db-pg19.md`; it was `immich-db`, `.9`), Debian 13, unprivileged, 2 cores / 4 GB / 32 GB on `local-lvm` (the host's SSD) |
| The guest itself | OpenTofu: `opentofu/proxmox/guests.tf` → `immich_db_pg19`. `prevent_destroy` + Proxmox `protection`. |
| Inside the guest | `scripts/immich-db-lxc-setup.sh`: Postgres 19 (PGDG), pgvector, VectorChord 1.5.0 from `pgsty/vchord` (pinned + sha256) |
| Who may connect | role `immich`, database `immich`, from the k3s nodes `.62` / `.63` only (`pg_hba.conf`) |
| Password | OpenBao `homelab/immich` → `DB_PASSWORD` → ExternalSecret `immich-secret` (after the cutover) |
| How Immich finds it | `DB_HOSTNAME: "192.168.68.10"` in `immich/values.yaml`, like Redis. Not a selector-less Service + EndpointSlice: Argo CD 3 excludes EndpointSlices by default (`resource.exclusions`), so it would never apply one. |
| Backups | Immich's own nightly database dump → `backups/` in the library on TrueNAS. `pct snapshot` before upgrades. |

## Why here

| Option | Verdict |
|---|---|
| Stay on the worker's local-path PVC | The database is a directory on one VM's disk (already near full), in a BestEffort pod with no backup of its own. |
| The shared Postgres LXC (.7) | Alpine, no VectorChord package. Immich expects a superuser, and a VectorChord bump (`ALTER EXTENSION` + `REINDEX`) shouldn't touch the *arr databases. |
| A VM on TrueNAS | Immich: the database belongs on local SSD, *never a network share of any kind*. And TrueNAS holds the photos and the database dumps: keep the database and its backup on different boxes. |
| **Own LXC on Proxmox, local SSD** | Native disk speed, cheap snapshots, its own failure domain, and the guest is code (`opentofu/proxmox`). |

## Part 1: build (Immich keeps running on the old database)

### 0. Checks
Old database, read-only:
```bash
kubectl -n media exec deploy/immich-postgres -- psql -U immich -d immich -c '\dx'
```
Expect `vchord 0.4.3`, `vector`, `cube`, `earthdistance` (and maybe `pg_trgm`, `unaccent`, `uuid-ossp`). If `vectors`
(pgvecto.rs, dropped in Immich 3.0) is listed, the restore skips it, as long as no Immich table still uses it. This must print `0`:
```bash
kubectl -n media exec deploy/immich-postgres -- psql -U immich -d immich -Atc "SELECT count(*) FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid JOIN pg_type t ON t.oid = a.atttypid
  WHERE c.relnamespace = 'public'::regnamespace AND t.typnamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'vectors')"
```
Size, collation, and settings attached to the database or role (a `pg_dump` doesn't carry those):
```bash
kubectl -n media exec deploy/immich-postgres -- psql -U immich -d immich \
  -c "SELECT pg_size_pretty(pg_database_size('immich')) AS size, datcollate FROM pg_database WHERE datname = 'immich'" \
  -c "SELECT * FROM pg_db_role_setting"
```
- Size: the 32 GB disk must hold it about three times over (data, the dump, WAL). It's usually a few GB.
- `datcollate`: the script uses `en_US.UTF-8`. Something else? Change `LOCALE` in the script before step 6.
- `pg_db_role_setting`: note any rows. A `search_path` mentioning `vectors` can go. Anything else gets
  repeated on the LXC after the restore (step 10).

Immich's nightly database dump is the backup after the move: Immich → **Administration → Settings → Backup Settings**,
database dumps enabled.

pve-b, from its shell:
```bash
pvesh get /nodes --output-format text   # the node name: guests.tf says "pve-b"
free -g                                 # needs ~4 GB free for the new LXC
ip -4 addr show vmbr0                   # its address
```
⚠️ **Which address is pve-b?** `opentofu/proxmox/providers.tf` and `proxmox-install.md` say `.11`. Gatus and
Homepage say `.89` (pve-a `.96`). Fix whichever is wrong **before step 4**: a wrong provider endpoint means no plan.
The commands below use `PVE_B`:
```bash
PVE_B=192.168.68.89   # or .11: what `ip -4 addr` printed
```
Not enough RAM on pve-b? Use pve-a: change `provider` **and** `node_name` together in `guests.tf`.

### 1. The IP
`192.168.68.9` sits next to the shared Postgres (.7) and CouchDB (.8). Make sure it's free (`ping -c2 192.168.68.9`
gets no answer, and it's not in the router's client list). Then **reserve or exclude it on the router**: the master
once moved from .93 to .63 by DHCP. Picking a different one? Change it in `guests.tf` and `README.md` now. At the cutover it's also in
`immich/values.yaml` (`DB_HOSTNAME`) and the Gatus check.

### 2. The container template (on pve-b, once)
```bash
pveam update
pveam download local debian-13-standard_13.6-1_amd64.tar.zst
pveam list local          # → local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst
```
`pveam` verifies the download against Proxmox's own checksums. A newer `13.x` in `pveam available --section system`
is fine: use it and change the file name in `guests.tf`. Tofu only reads it at creation (`ignore_changes`).

### 3. OpenTofu's access to Proxmox (once; skip if `make tofu-plan MOD=proxmox` already works)
The `proxmox` module has never been applied, so this is its first-time setup. Do it on **both** hosts: the module
configures both providers, and `tofu-env.fields` loads both tokens.
```bash
pveum user add tofu@pve --comment "OpenTofu (opentofu/proxmox)"
pveum acl modify / --users tofu@pve --roles PVEVMAdmin,PVEDatastoreUser,PVEAuditor
pveum acl modify /sdn/zones/localnetwork --users tofu@pve --roles PVESDNUser   # to use vmbr0 (PVE 8+)
pveum user token add tofu@pve tofu --privsep 0    # prints the secret ONCE
```
- Store **only the UUID it printed** in OpenBao `operator/opentofu`, as `TF_VAR_pve_a_api_token` /
  `TF_VAR_pve_b_api_token` (UI → `operator/` → `opentofu` → **Create new version**, keep the existing rows). The
  token ID `tofu@pve!tofu` is in code (`pve_token_id` in `variables.tf`); change it there if yours differs.
- Trust each host's CA on the machine you run tofu from, instead of `insecure = true`. Copy
  `/etc/pve/pve-root-ca.pem` from the host, then on Arch run `sudo trust anchor --store <file>`, and on macOS run
  `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain <file>`.
  `curl -sI https://$PVE_B:8006` shows no certificate error once it's trusted.
- `cp opentofu/proxmox/terraform.tfvars.example opentofu/proxmox/terraform.tfvars` (`account_id`, same as cloudflare's).

### 4. Create the LXC
```bash
source scripts/tofu-env.sh proxmox
make tofu-plan  MOD=proxmox   # expect exactly: 1 to add (proxmox_virtual_environment_container.immich_db), 0 to change, 0 to destroy
make tofu-apply MOD=proxmox
```
On pve-b: `pct list` shows `immich-db` running. The steps below run from your machine and call its VMID `$CT`:
```bash
CT=<vmid from pct list>
```

### 5. The password, in OpenBao first
CLAUDE.md's rule: a key goes into OpenBao **before** the sync that needs it. Adding it now is harmless, because the
ExternalSecret only reads the keys it lists. The value goes in through stdin, never on a command line:
```bash
openssl rand -base64 33 | tr -d '/+=\n' | bao kv patch homelab/immich DB_PASSWORD=-
bao kv get -field=DB_PASSWORD homelab/immich | wc -c     # > 20
```

### 6. Postgres inside the LXC
From the repo root on your machine:
```bash
scp scripts/immich-db-lxc-setup.sh root@$PVE_B:/root/
ssh root@$PVE_B "pct push $CT /root/immich-db-lxc-setup.sh /root/immich-db-lxc-setup.sh --perms 0755"
ssh -t root@$PVE_B "pct enter $CT"
# now inside the LXC:
/root/immich-db-lxc-setup.sh install     # paste DB_PASSWORD when asked (bao kv get -field=DB_PASSWORD homelab/immich)
```
It ends with `vchord 0.4.3` among the available extensions, `✅ install done`, and Postgres listening on `0.0.0.0:5432`.
It is safe to re-run, for example to change the password. It does **not** create the extensions: the restore brings them.

### 7. Can the cluster reach it? (Immich is still untouched)
```bash
kubectl -n media run pgcheck --rm -it --restart=Never --image=postgres:16-alpine -- \
  psql -h 192.168.68.9 -U immich -d immich -c 'SELECT version()'     # asks for the password
```
`PostgreSQL 16.x` means the route and `pg_hba.conf` are right. `no pg_hba.conf entry for host "…"` names the
address Postgres saw. If that isn't a node IP, adjust `ALLOWED_CLIENTS` in the script and re-run `install`.

## Part 2: cutover (Immich down, about 15–30 min)
Before starting: the cutover PR (`feat/immich-db-cutover`) is ready but **not merged**. Merge it during step 11, not
earlier. Once merged, any sync of `immich` points Immich at the LXC, empty or not.

### 8. Stop Immich
`immich` is a manual-sync app, so a manual scale stays put until the next sync:
```bash
kubectl -n media scale deploy immich-server immich-machine-learning --replicas=0
kubectl -n media get deploy immich-server immich-machine-learning      # 0/0
kubectl -n media exec deploy/immich-postgres -- psql -U immich -d immich -Atc \
  "SELECT count(*) FROM pg_stat_activity WHERE datname = 'immich' AND pid <> pg_backend_pid()"   # 0
```
Nothing below touches the old database or its PVC, so a worker VM snapshot is optional.

### 9. Dump the old database and count its rows
From the repo root (the counting query is the one the setup script uses, so both sides are counted the same way):
```bash
D=immich-pre-lxc-$(date +%F).dump
kubectl -n media exec deploy/immich-postgres -- pg_dump -U immich -d immich -Fc > "$D"
ls -lh "$D"                                   # not empty
SQL=$(sed -n 's/^COUNTS_SQL="\(.*\)"$/\1/p' scripts/immich-db-lxc-setup.sh)
kubectl -n media exec deploy/immich-postgres -- psql -U immich -d immich -At -F' ' -c "$SQL" > counts-old.txt
```
`kubectl exec` without `-t` passes the binary dump through untouched.

### 10. Restore into the LXC
```bash
scp "$D" root@$PVE_B:/root/
ssh root@$PVE_B "pct push $CT /root/$D /var/tmp/immich.dump && pct exec $CT -- /root/immich-db-lxc-setup.sh restore /var/tmp/immich.dump"
ssh root@$PVE_B "pct exec $CT -- /root/immich-db-lxc-setup.sh counts" > counts-new.txt
diff counts-old.txt counts-new.txt && echo "✅ same rows"
```
The restore runs in one transaction. It refuses a database that already has tables. A failure leaves the database
empty: fix the cause, then run it again. If step 0 found settings in `pg_db_role_setting`, repeat them now
(`pct enter $CT`, `runuser -u postgres -- psql -d immich`, `ALTER DATABASE immich SET …;`).

### 11. Merge the cutover PR, then sync in this order
1. **`immich-prereqs`: Sync with Prune ticked.** This removes the `immich-postgres` Deployment and Service, and
   adds `DB_PASSWORD` to the ExternalSecret. The old PVC stays.
   ```bash
   kubectl -n media get secret immich-secret -o jsonpath='{.data.DB_PASSWORD}' | wc -c   # > 0
   # 0? ESO hasn't refreshed yet:
   kubectl -n media annotate externalsecret immich-secret force-sync=$(date +%s) --overwrite
   ```
2. **`immich`: Sync.** It picks up the new `DB_HOSTNAME` (the LXC's IP) and `DB_PASSWORD`, and the replicas come back (the sync
   undoes step 8's scale-down). Still `0/0`? Scale both back with `--replicas=1`.
3. **`gatus`: Sync.** The *Immich Postgres* check now points at `192.168.68.9:5432`.

### 12. Verify
```bash
kubectl -n media logs deploy/immich-server --since=10m | grep -i -E 'error|database|migration'   # no errors
ssh root@$PVE_B "pct exec $CT -- runuser -u postgres -- psql -d immich -Atc \
  \"SELECT client_addr, count(*) FROM pg_stat_activity WHERE datname = 'immich' GROUP BY 1\""     # 192.168.68.62
```
In the browser, check each of these, which between them touch every extension:
- log in and open an album;
- smart search for something (CLIP vectors, `vchord`);
- open **People** (face vectors);
- open the **Map** (`earthdistance`).

Then upload a photo from the phone. Gatus *Immich Postgres* should be green.

### Rollback (same day, before new uploads matter)
Argo → `immich-prereqs` → **History and Rollback** → the previous revision (Prune), then the same for `immich`. The old
Deployment comes back on the untouched PVC. Then revert the cutover PR so git matches. Anything written to the LXC
after step 11 isn't in the old database: the photo files stay in the library, so re-upload them from the phone.

## Part 3: cleanup (a week or two later, after at least one Immich dump from the new database)
One PR:
- Delete `immich-prereqs/postgres.yaml` (by then only the old PVC) from git and from the kustomization. Sync
  `immich-prereqs` with Prune: local-path deletes the volume and frees disk on the worker. While there,
  `kubectl -n media get pvc` for the old Postgres 14 PVC (`immich-postgres-data`).
- The `immich-db` Secret is unused. Remove `immich_db_password` and its task from Ansible (`roles/immich`, keep the
  node label), from `vars/secrets.example.yaml`, `ansible/README.md` and `rebuild-from-zero.md`. Then
  `kubectl -n media delete secret immich-db`.
- `docs/index.md` → Known gaps: the Immich database is covered by Immich's dump now.
- Delete the dump files (your machine, `/root/` on pve-b, `/var/tmp/immich.dump` in the LXC). They hold all
  of Immich's metadata: locations, faces, albums.

## Day 2

**Get in:** `pct enter $CT` on pve-b, then `runuser -u postgres -- psql -d immich`. Logs: `journalctl -u postgresql@19-main`.

**`protection`:** if Proxmox refuses an operation because of it (a disk resize, a rollback), clear it for
that operation (`pct set $CT --protection 0`), then set it back. Otherwise the next plan shows the drift.

**OS and Postgres minor updates:** monthly in the LXC, `apt update && apt full-upgrade`. Minor versions are
binary-compatible. The restart drops Immich's connections for a moment.

### Upgrades
- **Immich** (the image pin in `immich/values.yaml` migrates the database one-way): snapshot the LXC on pve-b first,
  `pct snapshot $CT pre-immich-<version>`. If it goes wrong: scale Immich to 0, run `pct rollback $CT pre-immich-<version>`,
  and revert the pin. Once it's fine: `pct delsnapshot $CT pre-immich-<version>`. LVM-thin snapshots are cheap, but
  don't keep them for long.
- **VectorChord** (Renovate PR on `scripts/immich-db-lxc-setup.sh`, from `pgsty/vchord` since the Postgres 19 move):
  first check that Immich supports the new version. The PR must also change `VCHORD_SHA256` (the sha256 on the
  release page; the script refuses a mismatch). Merge, then:
  1. Scale Immich to 0.
  2. `pct snapshot $CT pre-vchord-<version>`.
  3. Push the script again (step 6), then `pct exec $CT -- /root/immich-db-lxc-setup.sh upgrade-vchord`, which
     restarts Postgres, runs `ALTER EXTENSION vchord UPDATE`, and reindexes `face_index` and `clip_index`.
  4. Sync `immich`.
- **Postgres major**: a new LXC and a dump-and-restore, never in place. 16 → 19: `docs/runbooks/immich-db-pg19.md`,
  the template for the next one too.
- **Resize:** CPU/RAM in `guests.tf` → plan → apply (live for an LXC). Change the memory settings in the script to match.
  Disk: grow only (`size` in `guests.tf`).

### Backups
Immich dumps the database every night (`pg_dumpall`, which is why the role is a superuser) into `backups/` in the
library on TrueNAS (`tank/photos/immich`), and keeps the last 14. That's the off-box copy. Check that a new
`immich-db-backup-*.sql.gz` appears the morning after the cutover. A Proxmox backup job for the LXC (vzdump) on top
of that: `docs/architecture/improvement-plan.md`, item 1.

### Disaster recovery (the LXC is gone)
1. `make tofu-plan MOD=proxmox` shows the container as **to add**. Apply it (steps 4 and 6; the password is still in OpenBao).
2. Restore the newest Immich dump, as in Immich's backup-and-restore docs:
   ```bash
   # in the LXC, after copying the dump in with pct push; Immich scaled to 0
   runuser -u postgres -- psql -c 'DROP DATABASE IF EXISTS immich'
   gunzip --stdout /var/tmp/immich-db-backup-<newest>.sql.gz \
     | sed "s/SELECT pg_catalog.set_config('search_path', '', false);/SELECT pg_catalog.set_config('search_path', 'public, pg_catalog', true);/g" \
     | runuser -u postgres -- psql -d postgres
   ```
   The dump also recreates the `immich` role with its password, which is the one in OpenBao. Errors about the
   `postgres` role (it is the one running the restore) are expected.
3. Sync `immich`, then check as in step 12.
