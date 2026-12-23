# Token + CA come from `source scripts/tofu-env.sh openbao` (VAULT_TOKEN = your login, VAULT_CACERT).
provider "vault" {
  address         = "https://192.168.68.91:8200"
  skip_tls_verify = true
}
