# One-time: adopt what was set up by hand (docs/platform/openbao.md, first-time setup) instead of
# creating it again. The first plan must say "N to import, 0 to add, 0 to change, 0 to destroy".
# Delete this file in a follow-up PR after that first apply.

import {
  to = vault_mount.homelab
  id = "homelab"
}

import {
  to = vault_mount.operator
  id = "operator"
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
  to = vault_auth_backend.approle
  id = "approle"
}

import {
  to = vault_auth_backend.userpass
  id = "userpass"
}

import {
  to = vault_approle_auth_backend_role.eso
  id = "auth/approle/role/eso"
}
