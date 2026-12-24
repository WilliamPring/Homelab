# Token + CA come from `source scripts/tofu-env.sh openbao`: VAULT_TOKEN = your own login (never root),
# VAULT_CACERT = OpenBao's self-signed CA, the same one ESO trusts. TLS is verified: no skip_tls_verify.
provider "vault" {
  address = "https://192.168.68.91:8200"
}
