# Adopt existing guests here, ONE per PR. `id` is "<node name>/<vmid>" (`qm list` / `pct list` on
# the host). Generate its config, then move it into guests.tf:
#   cd opentofu/proxmox && tofu plan -generate-config-out=generated.tf
# Delete each block after the apply that imported it.
#
# Start with something you can lose (the exit-node LXC .100, CouchDB .8), not Postgres or OpenBao.
#
# import {
#   provider = proxmox.pve_a
#   to       = proxmox_virtual_environment_container.exit_node
#   id       = "pve-a/<vmid>"
# }
