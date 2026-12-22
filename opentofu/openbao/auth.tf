# Auth methods. prevent_destroy: disabling one deletes every role/user in it, and with userpass
# that is your own login.

resource "vault_auth_backend" "approle" {
  type = "approle"
  path = "approle"

  lifecycle {
    prevent_destroy = true
  }
}

resource "vault_auth_backend" "userpass" {
  type = "userpass"
  path = "userpass"

  lifecycle {
    prevent_destroy = true
  }
}

# External Secrets Operator's login. Only the role: its secret-id is minted by hand and lives in
# the `openbao-approle` Secret (docs/platform/openbao.md). Minting it here would put it in state.
resource "vault_approle_auth_backend_role" "eso" {
  backend        = vault_auth_backend.approle.path
  role_name      = "eso"
  token_policies = [vault_policy.eso_read.name]
  token_ttl      = 3600  # 1h
  token_max_ttl  = 14400 # 4h
  # Never expires, unlimited uses: ESO re-logs in every hour with the same secret-id.
  secret_id_ttl      = 0
  secret_id_num_uses = 0
}

# NOT managed here: the userpass user `william`. Its password would end up in state (and plans);
# it stays `bao write auth/userpass/users/william …` by hand.
