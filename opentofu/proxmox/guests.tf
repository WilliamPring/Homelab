# One resource per guest, adopted one at a time (docs/platform/opentofu-proxmox.md, "Adopt a guest").
# Empty until the first import. Each block is what `tofu plan -generate-config-out` wrote, cleaned up.
#
# Rules for every guest that holds data (Postgres .7, OpenBao .91, Valkey .103, NFS .50, the k3s VMs):
#   lifecycle { prevent_destroy = true }
# Attributes only used at creation (template, clone, initialization) go in ignore_changes when the
# plan wants to REPLACE an adopted guest because of them.
