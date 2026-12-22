# KV v2 mounts. prevent_destroy: deleting a mount deletes EVERY secret in it, with no undo.
# A plan that wants to replace one is a bug in this file: stop and read it.

resource "vault_mount" "homelab" {
  path    = "homelab"
  type    = "kv"
  options = { version = "2" }

  lifecycle {
    prevent_destroy = true
  }
}

# Secrets only a person uses (operator/opentofu). eso-read can't read it, on purpose.
resource "vault_mount" "operator" {
  path    = "operator"
  type    = "kv"
  options = { version = "2" }

  lifecycle {
    prevent_destroy = true
  }
}
