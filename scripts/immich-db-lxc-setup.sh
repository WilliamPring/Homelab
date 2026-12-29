#!/usr/bin/env bash
# Immich's Postgres LXC: everything INSIDE the container. OpenTofu makes the container itself
# (opentofu/proxmox/guests.tf → immich_db_pg19). Run as root in the LXC: `pct enter <vmid>` on pve-b.
# Day 2 (upgrades, backups, disaster recovery): docs/runbooks/immich-db-lxc.md
# The Postgres 16 → 19 move to this LXC: docs/runbooks/immich-db-pg19.md
#
#   install            PGDG Postgres 19 + pgvector + VectorChord, config, pg_hba, role + database.
#                      Safe to re-run (to change a setting or the password).
#   restore <dump>     Restore a `pg_dump -Fc` of the old database into the EMPTY immich database.
#   counts             Exact row count of every table, to compare with the old database.
#   upgrade-vchord     After a VCHORD_VERSION bump: install it, ALTER EXTENSION, REINDEX.
set -euo pipefail
# `pct exec` can start with a minimal PATH; runuser, locale-gen and friends live in sbin.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# A locale that always exists, until en_US.UTF-8 is generated below: the one an SSH session brings
# along (e.g. from a Mac) usually doesn't exist here, and every perl/apt step then warns about it.
unset LANGUAGE
export LANG=C.UTF-8 LC_ALL=C.UTF-8

# A major upgrade is a new LXC + dump/restore, never a one-line bump: not tracked by Renovate.
# 19 since the move off the Postgres 16 LXC (immich_db). The script refuses to run on a cluster of
# another major, so this copy can't touch the old LXC by mistake.
PG_MAJOR=19
# Same as the old cluster (the official postgres image runs en_US.utf8). Text sort order only.
LOCALE=en_US.UTF-8
# VectorChord ships one .deb per Postgres major. Update BOTH lines together: the hash is the asset's
# sha256 on the GitHub release page (or the .deb.sha256 asset next to it). Then run `upgrade-vchord`.
# From pgsty/vchord: tensorchord/VectorChord's releases stopped at 1.1.1 (no Postgres 19 build), and
# pgsty/vchord is where Immich's own Postgres images get it (immich-app/base-images,
# postgres/versions.yaml). Check that Immich supports a new version before bumping it.
# renovate: datasource=github-releases depName=pgsty/vchord
VCHORD_VERSION="1.5.0"
VCHORD_SHA256="ae2c40877942f4882c7ebb7ef02553e6f2c83d5800ae98bc8a9bdc92342edf9e"
VCHORD_REPO="pgsty/vchord"

# The only clients are the k3s nodes: pod traffic to the LAN leaves with the node's IP (flannel
# masquerades it), so this means "the cluster, and nothing else on the network".
ALLOWED_CLIENTS=(192.168.68.62/32 192.168.68.63/32)

DB=immich
ROLE=immich
CONF_DIR="/etc/postgresql/${PG_MAJOR}/main"
UNIT="postgresql@${PG_MAJOR}-main"

COUNTS_SQL="SELECT table_name, (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM public.%I', table_name), false, true, '')))[1]::text FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1"

die() { echo "❌ $*" >&2; exit 1; }
as_pg() { runuser -u postgres -- "$@"; }
psql_q() { as_pg psql -X -v ON_ERROR_STOP=1 -At "$@"; }

preflight() {
  [[ $EUID -eq 0 ]] || die "run as root inside the LXC (pct enter <vmid> on pve-b)"
  # shellcheck source=/dev/null
  . /etc/os-release
  [[ ${VERSION_CODENAME:-} == trixie ]] || die "expected Debian 13 (trixie), got ${PRETTY_NAME:-unknown}"
  # Every cluster here must be PG_MAJOR's. Anything else means this is the wrong LXC, e.g. the old
  # Postgres 16 one (immich_db), which stays frozen as the rollback: don't change it with this copy.
  local dir
  for dir in /etc/postgresql/*/; do
    [[ -d $dir ]] || continue
    dir=${dir%/}
    [[ ${dir##*/} == "$PG_MAJOR" ]] \
      || die "this LXC has a Postgres ${dir##*/} cluster, and this script is for ${PG_MAJOR}: wrong LXC? (pct list on pve-b)"
  done
  export DEBIAN_FRONTEND=noninteractive
}

install_vchord() {
  local pkg="postgresql-${PG_MAJOR}-vchord"
  local arch
  arch=$(dpkg --print-architecture)
  # amd64 = any 64-bit x86 CPU, Intel included (AMD named the instruction set). Only amd64 and
  # arm64 are published.
  [[ $arch == amd64 || $arch == arm64 ]] || die "VectorChord has no .deb for '${arch}'"
  local deb="${pkg}_${VCHORD_VERSION}-1_${arch}.deb"
  # shellcheck disable=SC2016  # ${Version} is dpkg-query's field, not a shell variable
  if [[ $(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null || true) == "${VCHORD_VERSION}-1" ]]; then
    echo "   VectorChord ${VCHORD_VERSION} already installed"
    return
  fi
  # A damaged copy of this script (pasted, CRLF line endings, a cut line) shows up here first.
  [[ $VCHORD_SHA256 =~ ^[0-9a-f]{64}$ ]] \
    || die "VCHORD_SHA256 in this copy of the script is damaged ('${VCHORD_SHA256}'): copy the script again with scp + pct push (runbook step 6), don't paste it"
  [[ $VCHORD_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "VCHORD_VERSION in this copy of the script is damaged ('${VCHORD_VERSION}'): copy the script again"
  [[ $arch == amd64 ]] \
    || die "VCHORD_SHA256 is the amd64 package's hash: set the ${deb} hash from the release page"

  local url="https://github.com/${VCHORD_REPO}/releases/download/${VCHORD_VERSION}/${deb}"
  local tmp
  tmp=$(mktemp -d)
  echo "   downloading ${url}"
  curl -fSL --proto '=https' --tlsv1.2 --retry 3 --retry-delay 2 --retry-connrefused \
    -o "${tmp}/${deb}" "$url" \
    || die "download failed (above). Test from the LXC: curl -I https://github.com (DNS, gateway, proxy)"

  local got
  got=$(sha256sum "${tmp}/${deb}" | cut -d' ' -f1)
  if [[ $got != "$VCHORD_SHA256" ]]; then
    echo "❌ checksum mismatch for ${deb}" >&2
    echo "   expected ${VCHORD_SHA256}" >&2
    echo "   got      ${got}" >&2
    echo "   size     $(stat -c %s "${tmp}/${deb}") bytes, starts with: $(head -c 40 "${tmp}/${deb}" | tr -c '[:print:]' '.')" >&2
    echo "   A real .deb starts with '!<arch>'; text or HTML means something returned a page instead of the" >&2
    echo "   file (proxy, DNS filter). Kept for inspection: ${tmp}/${deb}" >&2
    echo "   Compare the hash with the asset's sha256 on the release page. If the release page shows ${got}," >&2
    echo "   the release changed: update VCHORD_SHA256 in the repo, not only here." >&2
    exit 1
  fi
  apt-get install -y -q "${tmp}/${deb}"
  rm -rf "$tmp"
}

cmd_install() {
  preflight

  echo "== locale ${LOCALE} (before the cluster exists: initdb reads it from the environment)"
  apt-get update -q
  apt-get install -y -q ca-certificates curl locales postgresql-common
  sed -i "s/^# *\(${LOCALE} UTF-8\)/\1/" /etc/locale.gen
  locale-gen
  update-locale LANG="$LOCALE"
  export LANG="$LOCALE" LC_ALL="$LOCALE"

  echo "== Postgres ${PG_MAJOR} + pgvector from PGDG (Debian 13 itself only has Postgres 17)"
  if ! compgen -G "/etc/apt/sources.list.d/pgdg*" >/dev/null; then
    /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y
  fi
  # apt.postgresql.org.sh only WARNS when the repository can't be fetched, and the install below then
  # fails with a misleading "Unable to locate package". Fail here, on the real error.
  apt-get update -q --error-on=any \
    || die "apt can't fetch a repository (above). For apt.postgresql.org: from the LXC, curl -I https://apt.postgresql.org (DNS, gateway, proxy, clock). Bad pgdg file? rm /etc/apt/sources.list.d/pgdg* and re-run"
  grep -q 'apt.postgresql.org' <<<"$(apt-cache policy "postgresql-${PG_MAJOR}")" \
    || die "postgresql-${PG_MAJOR} isn't offered by apt.postgresql.org: check /etc/apt/sources.list.d/pgdg*"
  # Data checksums, like the old cluster (initdb --data-checksums). Read when the package below
  # creates the cluster; it changes nothing on a cluster that already exists.
  mkdir -p /etc/postgresql-common/createcluster.d
  echo "initdb_options = '--data-checksums'" >/etc/postgresql-common/createcluster.d/immich.conf
  apt-get install -y -q "postgresql-${PG_MAJOR}" "postgresql-${PG_MAJOR}-pgvector"

  echo "== VectorChord ${VCHORD_VERSION}"
  install_vchord

  echo "== config: ${CONF_DIR}/conf.d/immich.conf"
  install -d -o postgres -g postgres "${CONF_DIR}/conf.d"
  cat >"${CONF_DIR}/conf.d/immich.conf" <<'EOF'
# Written by scripts/immich-db-lxc-setup.sh in the Homelab repo: change it there and re-run `install`.
listen_addresses = '*'                  # pg_hba.conf decides who may log in
shared_preload_libraries = 'vchord.so'  # VectorChord must load at start (Immich requirement)
# Sized for the 4 GB LXC in opentofu/proxmox/guests.tf: change both together.
shared_buffers = 1GB
effective_cache_size = 3GB
maintenance_work_mem = 512MB            # vector index builds (restore, REINDEX)
work_mem = 16MB
max_wal_size = 2GB                      # what Immich's own Postgres image uses
wal_compression = on
random_page_cost = 1.1                  # local SSD
effective_io_concurrency = 200
EOF

  echo "== pg_hba.conf: ${ROLE}@${DB} from ${ALLOWED_CLIENTS[*]} only"
  local hba="${CONF_DIR}/pg_hba.conf"
  sed -i '/^# BEGIN immich-db-lxc-setup$/,/^# END immich-db-lxc-setup$/d' "$hba"
  {
    echo "# BEGIN immich-db-lxc-setup"
    # host, not hostssl: Immich connects without TLS by default. LAN only, node IPs only.
    for c in "${ALLOWED_CLIENTS[@]}"; do
      printf 'host    %-8s %-8s %-18s scram-sha-256\n' "$DB" "$ROLE" "$c"
    done
    echo "# END immich-db-lxc-setup"
  } >>"$hba"

  systemctl restart "$UNIT"

  echo "== role ${ROLE} + database ${DB}"
  local pw="${IMMICH_DB_PASSWORD:-}"
  if [[ -z $pw ]]; then
    read -rsp "Password for ${ROLE} (OpenBao homelab/immich → DB_PASSWORD): " pw
    echo
  fi
  [[ ${#pw} -ge 20 ]] || die "that password is shorter than 20 characters"
  # SUPERUSER on purpose: Immich expects it (its nightly database dump runs pg_dumpall, and its
  # migrations create and update extensions). This LXC holds nothing but Immich's database.
  # The password goes in through the environment (\getenv), never on a command line.
  export IMMICH_DB_PASSWORD="$pw"
  as_pg psql -X -v ON_ERROR_STOP=1 -q <<SQL
\getenv pw IMMICH_DB_PASSWORD
SELECT 'CREATE ROLE ${ROLE} LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '${ROLE}') \gexec
ALTER ROLE ${ROLE} WITH LOGIN SUPERUSER PASSWORD :'pw';
SELECT 'CREATE DATABASE ${DB} OWNER ${ROLE}' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '${DB}') \gexec
SQL
  unset IMMICH_DB_PASSWORD pw

  echo "== check"
  local v
  v=$(psql_q -c "SHOW shared_preload_libraries")
  [[ $v == *vchord* ]] || die "shared_preload_libraries is '${v}', expected vchord.so"
  v=$(psql_q -c "SHOW data_checksums")
  [[ $v == on ]] || echo "⚠️  data_checksums is off (the cluster existed before this script ran)"
  v=$(psql_q -c "SELECT datcollate FROM pg_database WHERE datname = '${DB}'")
  [[ $v == "$LOCALE" ]] || echo "⚠️  ${DB} collation is ${v}, not ${LOCALE} (the cluster existed before this script ran)"
  psql_q -F' ' -c "SELECT name, default_version FROM pg_available_extensions WHERE name IN ('vchord', 'vector', 'cube', 'earthdistance', 'pg_trgm', 'unaccent', 'uuid-ossp') ORDER BY 1"
  echo "✅ install done. Listening on: $(ss -ltnH 'sport = :5432' | awk '{print $4}' | paste -sd' ')"
}

cmd_restore() {
  preflight
  local dump=${1:-}
  [[ -n $dump && -r $dump ]] || die "usage: $0 restore <file.dump>  (a pg_dump -Fc of the old database)"
  local n
  n=$(psql_q -d "$DB" -c "SELECT count(*) FROM pg_tables WHERE schemaname = 'public'")
  [[ $n == 0 ]] || die "${DB} already has ${n} tables. Restore only into an empty database: as postgres, DROP DATABASE ${DB}; then re-run install"

  local list=/var/tmp/immich-restore.list
  chown postgres: "$dump"
  as_pg pg_restore --list "$dump" >"$list"
  # pgvecto.rs ("vectors") is gone since Immich 3.0 and is not installed here. A leftover copy in
  # the old database is skipped (extension, its schema, its comment) instead of failing the restore.
  if grep -qE '(EXTENSION|SCHEMA) - vectors( |$)' "$list"; then
    echo "   skipping the leftover pgvecto.rs extension (vectors)"
    sed -i -E '/(EXTENSION|SCHEMA) - vectors( |$)|COMMENT - EXTENSION vectors( |$)/ s/^/;/' "$list"
  fi
  # Immich's two VectorChord indexes are left out, the way Immich's own major-upgrade image drops
  # them: an index built by an older VectorChord isn't carried across versions, and Immich rebuilds a
  # missing one when it next connects ("Reindexed clip_index" / "face_index" in its log). The
  # embeddings themselves are pgvector columns and are restored as usual.
  if grep -qE ' INDEX public (clip_index|face_index) ' "$list"; then
    echo "   skipping the vector indexes clip_index and face_index (Immich rebuilds them)"
    sed -i -E '/ INDEX public (clip_index|face_index) / s/^/;/' "$list"
  fi
  chown postgres: "$list"

  echo "== restoring $(du -h "$dump" | cut -f1) into ${DB} (one transaction: all or nothing)"
  as_pg pg_restore --dbname="$DB" --role="$ROLE" --no-owner --no-privileges \
    --single-transaction --exit-on-error --use-list="$list" "$dump"

  echo "== ANALYZE (planner statistics are not part of a dump)"
  as_pg vacuumdb --analyze-only --dbname="$DB" --jobs=2
  psql_q -F' ' -d "$DB" -c "SELECT extname, extversion FROM pg_extension ORDER BY 1"
  echo "✅ restored. Next: $0 counts, and compare with the old database (the runbook's count step)."
}

cmd_counts() {
  preflight
  psql_q -F' ' -d "$DB" -c "$COUNTS_SQL"
}

cmd_upgrade_vchord() {
  preflight
  install_vchord
  systemctl restart "$UNIT" # load the new vchord.so
  # Immich's documented procedure for a VectorChord bump (Immich stopped: runbook, "Upgrades").
  as_pg psql -X -v ON_ERROR_STOP=1 -d "$DB" <<'SQL'
ALTER EXTENSION vchord UPDATE;
REINDEX INDEX face_index;
REINDEX INDEX clip_index;
SQL
  psql_q -F' ' -d "$DB" -c "SELECT extname, extversion FROM pg_extension WHERE extname = 'vchord'"
}

case "${1:-}" in
  install) cmd_install ;;
  restore) cmd_restore "${2:-}" ;;
  counts) cmd_counts ;;
  upgrade-vchord) cmd_upgrade_vchord ;;
  *)
    sed -n '2,10p' "$0"
    exit 1
    ;;
esac
