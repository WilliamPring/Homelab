# opentofu/openbao

**Owns:** OpenBao's setup: the `homelab/` and `operator/` KV mounts, the `approle` and `userpass` logins, the
`eso-read` and `admin` policies, and External Secrets' `eso` role (7 resources).

**Doesn't own** (they'd land in state): secret values (`bao kv put/patch`), the `william` user and its password, ESO's
secret-id, the unseal key and root token. Nor the LXC itself. Those are in `docs/platform/openbao.md`.

## Files

| File | What |
|---|---|
| `main.tf` | ⭐ The resources: mounts, logins, policies, the `eso` role. Mounts and logins are `prevent_destroy`. |
| `providers.tf` | OpenBao's LAN address. Your own login (`VAULT_TOKEN`) + the pinned CA (`VAULT_CACERT`) come from `tofu-env.sh openbao`. |
| `imports.tf` | One-time adoption of the hand-made setup. Delete it once an apply has imported the 7 resources. |

Credentials: none from `operator/opentofu` beyond the shared state ones; it uses your own OpenBao login, never root.

## First apply (adopts what exists, creates nothing)
```bash
cp opentofu/openbao/terraform.tfvars.example opentofu/openbao/terraform.tfvars   # fill account_id
source scripts/tofu-env.sh openbao
make tofu-plan  MOD=openbao     # must say: 7 to import, 0 to add, 0 to change, 0 to destroy
make tofu-apply MOD=openbao     # from main, after merging
```
Then delete `imports.tf` in a follow-up PR. A small in-place update on the first plan (policy whitespace) is fine;
anything that says **destroy** or **replace** is not: fix the `.tf` to match `bao read`, never remove `prevent_destroy`.
A plan that already shows `0 to import` means the adoption is done: just delete `imports.tf`.

## Day to day
```bash
source scripts/tofu-env.sh openbao
make tofu-plan  MOD=openbao
make tofu-apply MOD=openbao    # only after reading the plan
```
Any change to mounts, policies, auth backends or roles: edit `main.tf`, plan, apply. Never change them with the
`bao` CLI or UI: that's drift.

## Gotchas
- `x509: certificate signed by unknown authority`: `VAULT_CACERT` isn't set; source `tofu-env.sh openbao` again in
  this shell. Don't "fix" it with `skip_tls_verify`.
- `permission denied` / `missing client token`: `VAULT_TOKEN` isn't set or expired; source `tofu-env.sh openbao` again.
