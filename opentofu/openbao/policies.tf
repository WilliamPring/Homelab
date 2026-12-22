# Policy text exactly as written in docs/platform/openbao.md (first-time setup). A whitespace
# difference shows as an in-place update on the first plan: harmless, but read it.

# ESO's AppRole: read every app's entry under homelab/, nothing else (not operator/).
resource "vault_policy" "eso_read" {
  name   = "eso-read"
  policy = <<-EOT
    path "homelab/data/*"     { capabilities = ["read"] }
    path "homelab/metadata/*" { capabilities = ["read", "list"] }
  EOT
}

# Your userpass login (william). Everything, including sudo paths: it's the operator account.
resource "vault_policy" "admin" {
  name   = "admin"
  policy = <<-EOT
    path "*" { capabilities = ["create", "read", "update", "delete", "list", "sudo"] }
  EOT
}
