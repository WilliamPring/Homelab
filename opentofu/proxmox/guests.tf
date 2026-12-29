# One resource per guest, adopted one at a time (docs/platform/opentofu-proxmox.md, "Adopt a guest").
# Empty until the first import. Each block is what `tofu plan -generate-config-out` wrote, cleaned up.
#
# Rules for every guest that holds data (Postgres .7, OpenBao .91, Valkey .103, NFS .50, the k3s VMs):
#   lifecycle { prevent_destroy = true }
# Attributes only used at creation (template, clone, initialization) go in ignore_changes when the
# plan wants to REPLACE an adopted guest because of them.

# ── immich_db: Immich's own Postgres 16 + VectorChord (CREATED here, not adopted) ───────────────
# RETIRING: replaced by immich_db_pg19 below (docs/runbooks/immich-db-pg19.md). Kept, untouched, as the
# rollback until the cleanup step removes it.
# Why its own LXC (not the shared Postgres .7, not the worker's local-path PVC), the one-time steps
# before the first apply, and the migration: docs/runbooks/immich-db-lxc.md. What runs INSIDE it is
# scripts/immich-db-lxc-setup.sh, not Tofu.
resource "proxmox_virtual_environment_container" "immich_db" {
  provider  = proxmox.pve_b
  node_name = "pve-b"
  # vm_id: left to Proxmox (next free id). Read it back: `tofu state show` or `pct list` on pve-b.

  description = "Immich Postgres 16 + VectorChord. Guest: opentofu/proxmox. Inside: docs/runbooks/immich-db-lxc.md"
  tags        = ["immich", "postgres", "tofu"] # lowercase + sorted, or Proxmox shows a diff forever

  unprivileged  = true
  protection    = true # Proxmox itself refuses to delete it (UI or API) while this is set
  start_on_boot = true
  started       = true

  # Starts before the guests with no order (the k3s worker), so Immich finds its database up.
  startup {
    order    = 1
    up_delay = 15
  }

  features {
    nesting = true # systemd on Debian 13 needs it; Proxmox's default for new unprivileged CTs
  }

  cpu {
    cores = 2
  }

  # Postgres is tuned for this size (shared_buffers etc. in the setup script): change both together.
  memory {
    dedicated = 4096
    swap      = 512
  }

  # The host's local SSD (LVM-thin), never NFS: Immich's own rule for its database. Grow only:
  # a smaller size means a new disk. `protection` also blocks disk changes: clear it for a resize.
  disk {
    datastore_id = "local-lvm"
    size         = 32
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr0"
  }

  # Downloaded on pve-b by hand (`pveam download local <file>`, runbook step 2), not by Tofu: that
  # would need Sys.Modify for the tofu token. Only read at creation, see ignore_changes.
  operating_system {
    template_file_id = "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"
    type             = "debian"
  }

  initialization {
    hostname = "immich-db"
    ip_config {
      ipv4 {
        # Must be free and reserved on the router before the first apply (runbook step 1). The same
        # IP is Immich's DB_HOSTNAME (immich/values.yaml), a Gatus check and README.md's addresses.
        address = "192.168.68.9/24"
        gateway = "192.168.68.1"
      }
    }
    # No SSH key and no root password: you get in with `pct enter <vmid>` on pve-b.
  }

  lifecycle {
    prevent_destroy = true
    # A newer template must never replace a database.
    ignore_changes = [operating_system]
  }
}

# ── immich_db_pg19: Immich's Postgres 19 + VectorChord 1.5 (replaces immich_db) ──────────────────
# A Postgres major upgrade is a NEW guest plus a dump and restore, never in place: the old LXC stays
# untouched as the rollback. Procedure: docs/runbooks/immich-db-pg19.md. Same shape as immich_db.
resource "proxmox_virtual_environment_container" "immich_db_pg19" {
  provider  = proxmox.pve_b
  node_name = "pve-b"
  # vm_id: left to Proxmox (next free id). Read it back: `tofu state show` or `pct list` on pve-b.

  description = "Immich Postgres 19 + VectorChord. Guest: opentofu/proxmox. Inside: docs/runbooks/immich-db-pg19.md"
  tags        = ["immich", "postgres", "tofu"] # lowercase + sorted, or Proxmox shows a diff forever

  unprivileged  = true
  protection    = true # Proxmox itself refuses to delete it (UI or API) while this is set
  start_on_boot = true
  started       = true

  # Starts before the guests with no order (the k3s worker), so Immich finds its database up.
  startup {
    order    = 1
    up_delay = 15
  }

  features {
    nesting = true # systemd on Debian 13 needs it; Proxmox's default for new unprivileged CTs
  }

  cpu {
    cores = 2
  }

  # Postgres is tuned for this size (shared_buffers etc. in the setup script): change both together.
  memory {
    dedicated = 4096
    swap      = 512
  }

  # The host's local SSD (LVM-thin), never NFS: Immich's own rule for its database. Grow only.
  disk {
    datastore_id = "local-lvm"
    size         = 32
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr0"
  }

  # The same template as immich_db, already on pve-b. Only read at creation, see ignore_changes.
  operating_system {
    template_file_id = "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"
    type             = "debian"
  }

  initialization {
    hostname = "immich-db-pg19"
    ip_config {
      ipv4 {
        # Must be free and reserved on the router before the first apply (runbook step 1). At the
        # cutover the same IP becomes Immich's DB_HOSTNAME, the Gatus check and README.md's address.
        address = "192.168.68.10/24"
        gateway = "192.168.68.1"
      }
    }
    # No SSH key and no root password: you get in with `pct enter <vmid>` on pve-b.
  }

  lifecycle {
    prevent_destroy = true
    # A newer template must never replace a database.
    ignore_changes = [operating_system]
  }
}
