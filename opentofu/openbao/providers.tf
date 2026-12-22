# LAN address on purpose: OpenBao is never behind the Cloudflare tunnel. Reachable from the Arch
# box over the LAN or Tailscale, never from CI.
# Token + CA come from the environment (`source scripts/tofu-env.sh openbao`):
#   VAULT_TOKEN   your userpass login (policy admin). Never the root token.
#   VAULT_CACERT  OpenBao's self-signed cert, from the ESO store ConfigMap: verified, not skipped.
# The provider then works with a short-lived child token (20 min) it makes from VAULT_TOKEN.
provider "vault" {
  address = "https://192.168.68.91:8200"
}
