# shellcheck shell=bash
# scripts/tofu-env.sh — load the OpenTofu credentials from OpenBao into THIS shell.
#
#   source scripts/tofu-env.sh [module]   # bash or zsh, from anywhere inside the repo; default cloudflare
#   make tofu-plan MOD=<module>           # then plan / apply (docs/platform/opentofu.md)
#
# SOURCE it, don't run it: a script can't set variables in the shell that started it.
# Values come from OpenBao operator/opentofu: a separate KV mount, NOT homelab/, because ESO's
# policy reads all of homelab/* and the cluster has no business holding the Cloudflare token.
# They only live in this shell's environment: never in a file, never on a command line. Close the terminal (or `unset` them) when done.
#
# Every module gets the shared state credentials:
#   AWS_ACCESS_KEY_ID      R2 S3 key for the state bucket (the s3 backend reads these names)
#   AWS_SECRET_ACCESS_KEY
#   TF_VAR_state_passphrase  encrypts the state and plans (var.state_passphrase)
# plus ONLY the fields its own opentofu/<module>/tofu-env.fields lists (one name per line, also
# read from operator/opentofu), e.g. cloudflare → CLOUDFLARE_API_TOKEN. So planning one module
# never puts another module's token in your shell. TOFU_ENV_MODULE records which one is loaded;
# `make tofu-plan MOD=…` refuses a mismatch. Switching modules: open a new shell, or source again.
#
# Needs: the `bao` CLI and a route to OpenBao (LAN or Tailscale). Logs in with userpass if
# BAO_TOKEN isn't set already. Settings: BAO_ADDR (default https://192.168.68.91:8200),
# BAO_USER (default william), BAO_CACERT (default: the CA from the repo's ESO store ConfigMap).

_tofu_env() {
  # all locals declared once: zsh prints a variable that `local` re-declares in a loop
  local root ca field value mod fields
  mod="${1:-cloudflare}"
  root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "tofu-env: run this inside the Homelab repo" >&2; return 1; }
  [ -f "$root/opentofu/$mod/versions.tf" ] || { echo "tofu-env: no module opentofu/$mod" >&2; return 1; }
  command -v bao >/dev/null 2>&1 || { echo "tofu-env: install the bao CLI first (brew install openbao)" >&2; return 1; }

  export BAO_ADDR="${BAO_ADDR:-https://192.168.68.91:8200}"
  if [ -z "${BAO_CACERT:-}" ]; then
    # OpenBao's cert is self-signed; trust exactly it, not "skip verify". Same source as
    # scripts/openbao-import.sh: the PEM under `ca.crt: |` in the ESO store's ConfigMap.
    ca="${TMPDIR:-/tmp}/openbao-ca.$$.pem"
    sed -n '/^  ca\.crt: |/,$p' "$root/kubernetes/apps/external-secrets/external-secrets-store/openbao-ca.yaml" \
      | tail -n +2 | sed 's/^    //' > "$ca"
    export BAO_CACERT="$ca"
  fi

  if [ -z "${BAO_TOKEN:-}" ]; then
    BAO_TOKEN=$(bao login -method=userpass -token-only username="${BAO_USER:-william}") || { echo "tofu-env: OpenBao login failed" >&2; return 1; }
    export BAO_TOKEN
  fi

  # A field from another module's file is unset first, so a re-source never keeps it.
  unset TOFU_ENV_MODULE
  # One name per line (zsh doesn't word-split "$var", so no space-separated lists here).
  fields=$(printf '%s\n' AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY TF_VAR_state_passphrase)
  if [ -f "$root/opentofu/$mod/tofu-env.fields" ]; then
    fields="$fields
$(grep -Ev '^[[:space:]]*(#|$)' "$root/opentofu/$mod/tofu-env.fields")"
  fi
  while read -r field; do
    [ -n "$field" ] && unset "$field"
  done <<< "$(cat "$root"/opentofu/*/tofu-env.fields 2>/dev/null | grep -Ev '^[[:space:]]*(#|$)')"
  while read -r field; do
    [ -n "$field" ] || continue
    value=$(bao kv get -field="$field" operator/opentofu) || { echo "tofu-env: operator/opentofu has no $field (docs/platform/opentofu.md, step 5)" >&2; return 1; }
    export "$field=$value"
  done <<< "$fields"
  # The openbao module's provider (hashicorp/vault) reads VAULT_*, not BAO_*: hand it your own
  # login and the pinned CA. Only for that module, so no other plan holds an OpenBao token.
  unset VAULT_ADDR VAULT_CACERT VAULT_TOKEN
  if [ "$mod" = openbao ]; then
    export VAULT_ADDR="$BAO_ADDR" VAULT_CACERT="$BAO_CACERT" VAULT_TOKEN="$BAO_TOKEN"
  fi
  export TOFU_ENV_MODULE="$mod"
  echo "tofu-env: module $mod: loaded $(printf '%s' "$fields" | tr '\n' ' ')"
}

_tofu_env "$@"
unset -f _tofu_env
