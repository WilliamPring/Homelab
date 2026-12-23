# Adopt the hand-made setup. First plan: 7 to import, 0 to add/change/destroy. Delete after that apply.
import {
  to = vault_mount.homelab
  id = "homelab"
}
import {
  to = vault_mount.operator
  id = "operator"
}
import {
  to = vault_auth_backend.approle
  id = "approle"
}
import {
  to = vault_auth_backend.userpass
  id = "userpass"
}
import {
  to = vault_policy.eso_read
  id = "eso-read"
}
import {
  to = vault_policy.admin
  id = "admin"
}
import {
  to = vault_approle_auth_backend_role.eso
  id = "auth/approle/role/eso"
}
