#!/usr/bin/env bash
# scripts/tofu-tunnel-adopt.sh — bring the EXISTING Cloudflare tunnel under OpenTofu, one time.
# Nothing in Cloudflare changes: OpenTofu imports what is live. Runbook:
# docs/runbooks/cloudflare-tunnel-opentofu.md
#
#   source scripts/tofu-env.sh                  # token + R2 keys + passphrase in this shell
#   scripts/tofu-tunnel-adopt.sh imports        # 1. print the tunnel, its routes and its DNS
#                                               #    records; write opentofu/cloudflare/imports.tf
#   (cd opentofu/cloudflare && tofu plan -generate-config-out=tunnel.tf)
#   scripts/tofu-tunnel-adopt.sh tidy           # 2. swap the literal ids in tunnel.tf for variables
#
# imports.tf is gitignored (it holds literal ids) and is deleted after the first apply.
# Needs: curl, jq, the token with Account → Cloudflare Tunnel → Edit (and the DNS/Access it had).
# More than one tunnel on the account: set TUNNEL_ID=<id> to pick one.
set -euo pipefail

cmd=${1:-}

die() { echo "tofu-tunnel-adopt: $*" >&2; exit 1; }

root=$(git rev-parse --show-toplevel 2>/dev/null) || die "run this inside the Homelab repo"
dir="$root/opentofu/cloudflare"
tfvars="$dir/terraform.tfvars"
imports="$dir/imports.tf"
generated="$dir/tunnel.tf"

command -v jq >/dev/null || die "install jq first"
[ -f "$tfvars" ] || die "no $tfvars (copy terraform.tfvars.example and fill it in)"
: "${CLOUDFLARE_API_TOKEN:?run: source scripts/tofu-env.sh}"

tfval() { sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"([^\"]*)\".*/\1/p" "$tfvars" | head -n1; }
ACC=$(tfval account_id)
ZONE=$(tfval zone_id)
DOMAIN=$(tfval domain); DOMAIN=${DOMAIN:-williampring.ca}
[ -n "$ACC" ] && [ -n "$ZONE" ] || die "account_id / zone_id missing in terraform.tfvars"

# GET a Cloudflare API path; on failure print Cloudflare's own error (code + message) and stop.
api() {
  local out
  out=$(curl -sS -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" "https://api.cloudflare.com/client/v4$1") \
    || die "request failed: $1"
  if ! jq -e '.success == true' >/dev/null 2>&1 <<<"$out"; then
    echo "Cloudflare API error on $1:" >&2
    jq -c '.errors' <<<"$out" >&2 2>/dev/null || echo "$out" >&2
    echo "(a 10000/403 here usually means the token lacks Account → Cloudflare Tunnel → Edit)" >&2
    exit 1
  fi
  printf '%s' "$out"
}

pick_tunnel() {
  local tunnels n
  tunnels=$(api "/accounts/$ACC/cfd_tunnel?is_deleted=false&per_page=50")
  n=$(jq '.result | length' <<<"$tunnels")
  [ "$n" -gt 0 ] || die "no tunnels on this account"
  if [ -n "${TUNNEL_ID:-}" ]; then
    TID=$TUNNEL_ID
  elif [ "$n" -eq 1 ]; then
    TID=$(jq -r '.result[0].id' <<<"$tunnels")
  else
    echo "More than one tunnel; pick one and re-run with TUNNEL_ID=<id>:" >&2
    jq -r '.result[] | "  \(.id)  \(.name)  status=\(.status)"' <<<"$tunnels" >&2
    exit 1
  fi
  TNAME=$(jq -r --arg t "$TID" '.result[] | select(.id == $t) | .name' <<<"$tunnels")
  [ -n "$TNAME" ] || die "tunnel $TID not found on this account"
  TSTATUS=$(jq -r --arg t "$TID" '.result[] | select(.id == $t) | .status' <<<"$tunnels")
  TREMOTE=$(jq -r --arg t "$TID" '.result[] | select(.id == $t) | .remote_config' <<<"$tunnels")
}

cmd_imports() {
  [ ! -e "$imports" ] || die "$imports already exists (delete it to start over)"
  pick_tunnel

  echo "Tunnel: $TNAME  ($TID)  status=$TSTATUS  remote_config=$TREMOTE"
  if [ "$TREMOTE" != "true" ]; then
    cat >&2 <<EOF

This tunnel is LOCALLY managed: its routes live in a config.yml next to cloudflared, not in
Cloudflare, so OpenTofu can't see or manage them yet. Migrate it first (one click, no downtime):
Zero Trust → Networks → Tunnels → $TNAME → "Migrate". Then run this again.
EOF
    exit 1
  fi

  echo
  echo "Routes (in order; the last one should be the catch-all):"
  api "/accounts/$ACC/cfd_tunnel/$TID/configurations" \
    | jq -r '.result.config.ingress[] | "  \(.hostname // "(catch-all)")\(.path // "")  →  \(.service)"'

  echo
  echo "DNS records pointing at this tunnel:"
  local records
  records=$(api "/zones/$ZONE/dns_records?type=CNAME&per_page=100" \
    | jq -c --arg c "$TID.cfargotunnel.com" '[.result[] | select(.content == $c) | {id, name, proxied}]')
  [ "$(jq 'length' <<<"$records")" -gt 0 ] || die "no CNAME points at $TID.cfargotunnel.com"
  jq -r '.[] | "  \(.name)  proxied=\(.proxied)"' <<<"$records"

  {
    echo "# Made by scripts/tofu-tunnel-adopt.sh. Gitignored. Delete after the first apply."
    echo
    printf 'import {\n  to = cloudflare_zero_trust_tunnel_cloudflared.homelab\n  id = "%s/%s"\n}\n\n' "$ACC" "$TID"
    printf 'import {\n  to = cloudflare_zero_trust_tunnel_cloudflared_config.homelab\n  id = "%s/%s"\n}\n' "$ACC" "$TID"
    jq -r --arg zone "$ZONE" --arg dom ".$DOMAIN" '.[] |
      (.name | rtrimstr($dom) | gsub("[^A-Za-z0-9]"; "_")) as $label |
      "\nimport {\n  to = cloudflare_dns_record.tunnel_\($label)\n  id = \"\($zone)/\(.id)\"\n}"' <<<"$records"
  } > "$imports"

  local n
  n=$(( 2 + $(jq 'length' <<<"$records") ))
  cat <<EOF

Wrote $imports ($n import blocks).
Next:
  cd opentofu/cloudflare
  tofu plan -generate-config-out=tunnel.tf     # expect: $n to import, 1 to add (Pulse), 0 to change, 0 to destroy
  cd -
  scripts/tofu-tunnel-adopt.sh tidy
EOF
}

cmd_tidy() {
  [ -f "$generated" ] || die "no $generated yet (run tofu plan -generate-config-out=tunnel.tf first)"
  [ -f "$imports" ] || die "no $imports (it holds the tunnel id that tidy needs)"
  TID=$(sed -nE 's|^[[:space:]]*id = "[0-9a-f]+/([0-9a-f-]{36})".*|\1|p' "$imports" | head -n1)
  [ -n "$TID" ] || die "couldn't read the tunnel id from $imports"

  local tmp ref
  tmp=$(mktemp)
  ref='cloudflare_zero_trust_tunnel_cloudflared.homelab.id'
  # Literal ids → variables / references, so the public repo holds no account, zone or tunnel id
  # and the CNAMEs follow the tunnel if it is ever replaced. The ids are hex, so they are safe in
  # a sed pattern. "$TID.cfargotunnel.com" first, so the bare "$TID" rule doesn't eat it.
  sed -e "s|\"$TID\\.cfargotunnel\\.com\"|\"\${$ref}.cfargotunnel.com\"|g" \
      -e "s|\"$TID\"|$ref|g" \
      -e "s|\"$ACC\"|var.account_id|g" \
      -e "s|\"$ZONE\"|var.zone_id|g" \
      "$generated" > "$tmp"
  {
    echo "# The Cloudflare tunnel (deploy., bark., pulse., public-immich.): the tunnel, its routes and"
    echo "# its DNS records. Generated by tofu plan -generate-config-out, then tidied by"
    echo "# scripts/tofu-tunnel-adopt.sh. Change routes HERE, never in the dashboard: the config resource"
    echo "# owns the WHOLE route list. docs/runbooks/cloudflare-tunnel-opentofu.md"
    echo
    grep -v -e '^# __generated__' -e '^# Please review these resources' "$tmp"
  } > "$generated"
  rm -f "$tmp"
  command -v tofu >/dev/null && tofu fmt "$generated" >/dev/null

  echo "Tidied $generated."
  if grep -nE '[0-9a-f]{32}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' "$generated"; then
    echo "⚠️  Lines above still hold a literal id. Don't commit until they're gone; paste them to the chat." >&2
    exit 1
  fi
  echo "No literal ids left. Next: (cd opentofu/cloudflare && tofu plan)  # still only imports + Pulse"
}

case "$cmd" in
  imports) cmd_imports ;;
  tidy)    cmd_tidy ;;
  *) die "usage: $0 imports | tidy" ;;
esac
