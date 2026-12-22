# OpenTofu: OpenBao configuration

`opentofu/openbao/` describes how OpenBao is **set up**: which KV mounts exist, the policies, the auth methods
and External Secrets' AppRole role. It replaces the copy-paste "first-time setup" block in
[`openbao.md`](openbao.md) with code that is reviewed, diffable and drift-checked.

It does **not** hold secrets. App values stay `bao kv put/patch` (`openbao.md`). Never put a value in a `.tf`
file, `terraform.tfvars` or a `tofu` command line: it would end up in the state and the plans.

| File | What |
|---|---|
| `mounts.tf` | KV v2 `homelab/` (every app) and `operator/` (people only). `prevent_destroy`: deleting a mount deletes every secret in it. |
| `policies.tf` | `eso-read` (ESO: read `homelab/*` only) and `admin` (your login). |
| `auth.tf` | `approle` + `userpass` methods (`prevent_destroy`), and the `eso` AppRole role (1h tokens). |
| `imports.tf` | One-time adoption of what was made by hand. Delete after the first apply. |
| `versions.tf`, `providers.tf`, `variables.tf` | Pins (`hashicorp/vault`, which speaks OpenBao's API), R2 state `openbao/terraform.tfstate`, encryption. |

## Not managed here, on purpose
| What | Why | Where it lives |
|---|---|---|
| Secret values | Would be copied into state and plans | `bao kv put/patch` |
| userpass user `william` | Its password would be in state | `bao write auth/userpass/users/william …` |
| ESO's secret-id | Same; it's a credential | Minted by hand into the `openbao-approle` Secret (`openbao.md`) |
| Unseal key, root token | Break-glass, offline | `/etc/openbao/openbao.env` + password manager |
| The LXC itself, TLS cert | Not OpenBao's API | Proxmox / `openbao.md` |

## How it connects
- From the Arch box, over the LAN (`https://192.168.68.91:8200`) or Tailscale. Never from CI (CI only runs
  `validate`), never through the Cloudflare tunnel.
- `source scripts/tofu-env.sh openbao` logs you in with **your** userpass account (policy `admin`) and exports
  `VAULT_ADDR`, `VAULT_CACERT` (the pinned cert from the ESO store, verified) and `VAULT_TOKEN` for this module only.
  The provider then makes a 20-minute child token from it. Never use the root token.
- State: same R2 bucket and passphrase as cloudflare, its own key. It holds policy text, mount settings and the
  `eso` role-id (not a secret-id). Encrypted anyway.

## First apply (adopting what exists)
```bash
cd opentofu/openbao && cp terraform.tfvars.example terraform.tfvars   # fill account_id (same as cloudflare's)
cd ../.. && source scripts/tofu-env.sh openbao
make tofu-plan MOD=openbao
```
The plan must say **`Plan: 7 to import, 0 to add, 0 to change, 0 to destroy.`**

Small in-place updates on the first plan are possible and fine to apply if they only restate what's live:
- a policy whose whitespace differs from the doc's version,
- a mount or auth `description`/tune default that reads back differently.

Anything that says **destroy** or **must be replaced**: stop. `prevent_destroy` will refuse it anyway; fix the
`.tf` to match what's live (`bao read sys/mounts/homelab`, `bao read auth/approle/role/eso`, `bao policy read eso-read`).

Then `make tofu-apply MOD=openbao`, and `make tofu-plan MOD=openbao` again → **No changes**. In a follow-up PR,
delete `imports.tf`.

Check ESO is untouched: `kubectl get clustersecretstore openbao` → Valid, and any `force-sync` still works.

## Day to day
- New policy, new mount, a second AppRole role: edit the `.tf`, PR, plan on the branch, merge, plan + apply from `main`.
- Drift check: `make tofu-plan MOD=openbao` → *No changes*. A change you didn't make = someone clicked in the
  UI or ran `bao policy write`. Put it in code, or let the apply undo it.
- Rebuilding OpenBao from scratch: init + unseal by hand (`openbao.md`), create the `william` user with the root
  token, `bao secrets enable -path=operator -version=2 kv` and re-create `operator/opentofu` (tofu-env needs it
  for the state). With `imports.tf` gone, `make tofu-apply MOD=openbao` creates the rest. ⚠️ The `operator`
  mount then already exists: import it (an `import {}` block) instead of creating it. Then restore the secrets themselves from the LXC backup (Proxmox), or re-enter them.

## Gotchas
- `permission denied` on plan: `VAULT_TOKEN` expired (userpass default TTL). `source scripts/tofu-env.sh openbao` again
  with `unset BAO_TOKEN` first.
- `x509: certificate signed by unknown authority`: `VAULT_CACERT` isn't set; you sourced another module.
- `Error: Instance cannot be destroyed`: `prevent_destroy` did its job. Read the plan: a renamed `path` or `type`
  forces a replace, which for a mount means losing its data.
