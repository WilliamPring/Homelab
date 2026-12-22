# Token + CA come from `source scripts/tofu-env.sh openbao` (VAULT_TOKEN = your login, VAULT_CACERT).
provider "vault" {
  address = "https://192.168.68.91:8200"
}

# prevent_destroy: removing a mount or auth method deletes everything in it.
resource "vault_mount" "homelab" {
  path    = "homelab"
  type    = "kv"
  options = { version = "2" }
  lifecycle { prevent_destroy = true }
}

resource "vault_mount" "operator" {
  path    = "operator"
  type    = "kv"
  options = { version = "2" }
  lifecycle { prevent_destroy = true }
}

resource "vault_auth_backend" "approle" {
  type = "approle"
  lifecycle { prevent_destroy = true }
}

resource "vault_auth_backend" "userpass" {
  type = "userpass"
  lifecycle { prevent_destroy = true }
}

resource "vault_policy" "eso_read" {
  name   = "eso-read"
  policy = <<-EOT
    path "homelab/data/*"     { capabilities = ["read"] }
    path "homelab/metadata/*" { capabilities = ["read", "list"] }
  EOT
}

resource "vault_policy" "admin" {
  name   = "admin"
  policy = <<-EOT
    path "*" { capabilities = ["create", "read", "update", "delete", "list", "sudo"] }
  EOT
}

# ESO's login. Its secret-id stays hand-made (it would land in state).
resource "vault_approle_auth_backend_role" "eso" {
  backend            = vault_auth_backend.approle.path
  role_name          = "eso"
  token_policies     = [vault_policy.eso_read.name]
  token_ttl          = 3600
  token_max_ttl      = 14400
  secret_id_ttl      = 0
  secret_id_num_uses = 0
}
