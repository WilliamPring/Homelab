#!/usr/bin/env bash
# scripts/tofu-init.sh — initialize terraform.tfvars for all OpenTofu modules.
#
# Reads the Cloudflare account ID from opentofu/cloudflare/terraform.tfvars
# (or prompts if missing) and creates terraform.tfvars for any module that
# doesn't have one yet. Module-specific variables (like Proxmox API tokens)
# are prompted interactively.
#
# Usage: bash scripts/tofu-init.sh

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ACCOUNT_ID=""

get_account_id() {
  if [ -n "$ACCOUNT_ID" ]; then
    return 0
  fi

  if [ -f "$ROOT/opentofu/cloudflare/terraform.tfvars" ]; then
    ACCOUNT_ID="$(grep -E '^account_id' "$ROOT/opentofu/cloudflare/terraform.tfvars" | sed 's/.*= *"//;s/".*//')"
  fi

  if [ -z "$ACCOUNT_ID" ]; then
    read -rp "Cloudflare account ID: " ACCOUNT_ID
  fi

  echo "account_id: $ACCOUNT_ID"
}

init_cloudflare() {
  local tf="$ROOT/opentofu/cloudflare/terraform.tfvars"
  if [ -f "$tf" ]; then
    echo "cloudflare: terraform.tfvars already exists — skipping"
    return 0
  fi

  get_account_id
  cat > "$tf" <<EOF
account_id = "$ACCOUNT_ID"
EOF
  echo "cloudflare: created $tf"
}

init_openbao() {
  local tf="$ROOT/opentofu/openbao/terraform.tfvars"
  if [ -f "$tf" ]; then
    echo "openbao: terraform.tfvars already exists — skipping"
    return 0
  fi

  get_account_id
  cat > "$tf" <<EOF
account_id = "$ACCOUNT_ID"
EOF
  echo "openbao: created $tf"
}

init_proxmox() {
  local tf="$ROOT/opentofu/proxmox/terraform.tfvars"
  if [ -f "$tf" ]; then
    echo "proxmox: terraform.tfvars already exists — skipping"
    return 0
  fi

  get_account_id

  local pve_a=""
  local pve_b=""
  local pve_a_token=""
  local pve_b_token=""

  while [ -z "$pve_a" ]; do
    read -rp "Proxmox A address (e.g. 192.168.68.10): " pve_a
  done

  while [ -z "$pve_b" ]; do
    read -rp "Proxmox B address (e.g. 192.168.68.11): " pve_b
  done

  echo ""
  echo "API tokens: create tofu@pve users in each PVE host and generate tokens."
  echo "Format: <user>@pve!<token-name>=<token-value>"
  echo ""

  while [ -z "$pve_a_token" ]; do
    read -rp "PVE A API token (tofu@pve!...)  : " pve_a_token
  done

  while [ -z "$pve_b_token" ]; do
    read -rp "PVE B API token (tofu@pve!...)  : " pve_b_token
  done

  cat > "$tf" <<EOF
account_id = "$ACCOUNT_ID"

pve_a_address = "$pve_a"
pve_b_address = "$pve_b"

pve_a_api_token = "$pve_a_token"
pve_b_api_token = "$pve_b_token"
EOF
  echo "proxmox: created $tf"
}

echo "=== OpenTofu module initialization ==="
echo ""

init_cloudflare
echo ""
init_openbao
echo ""
init_proxmox
echo ""
echo "=== All modules initialized ==="
echo ""
echo "Next steps:"
echo "  source scripts/tofu-env.sh <module>"
echo "  make tofu-plan MOD=<module>"
