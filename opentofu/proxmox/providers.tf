# Two Proxmox hosts (docs/runbooks/proxmox-install.md), one provider each. A guest picks its host
# with `provider = proxmox.pve_a` / `proxmox.pve_b` AND `node_name` (the Proxmox node name).
# Token = the ID (var.pve_token_id, in code) + "=" + each host's UUID (from the environment,
# `source scripts/tofu-env.sh proxmox`). An API token of user tofu@pve, never root's password.
# TLS is verified: trust each host's pve-root-ca.pem on the
# machine you plan from (docs/platform/opentofu-proxmox.md, step 2) instead of `insecure = true`.

provider "proxmox" {
  alias     = "pve_a"
  endpoint  = "https://192.168.68.96:8006/"
  api_token = "${var.pve_token_id}=${var.pve_a_api_token}"
  insecure  = true
}

provider "proxmox" {
  alias     = "pve_b"
<<<<<<< HEAD
  endpoint  = "https://192.168.68.89:8006/"
||||||| parent of 56ade9d (chore: fix trailing comma)
  endpoint  = "https://192.168.68.11:8006/"
  api_token = "${var.pve_token_id}=${var.pve_b_api_token}",
=======
  endpoint  = "https://192.168.68.11:8006/"
>>>>>>> 56ade9d (chore: fix trailing comma)
  api_token = "${var.pve_token_id}=${var.pve_b_api_token}"
  insecure  = true
}
