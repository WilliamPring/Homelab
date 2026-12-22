# OpenTofu: OpenBao configuration

`opentofu/openbao/` manages how OpenBao is **set up**: the `homelab/` and `operator/` mounts, the `approle` and
`userpass` logins, the `eso-read` and `admin` policies, and ESO's `eso` role. Change those here, not with `bao`.

Not here, because they'd land in state: secret values (`bao kv put/patch`), the `william` password, ESO's
secret-id, the unseal key and root token ([`openbao.md`](openbao.md)).

## First apply (adopts what exists, creates nothing)
```bash
cp opentofu/openbao/terraform.tfvars.example opentofu/openbao/terraform.tfvars   # fill account_id
source scripts/tofu-env.sh openbao        # your own login, never root
make tofu-plan MOD=openbao                # must say: 7 to import, 0 to add, 0 to change, 0 to destroy
make tofu-apply MOD=openbao               # from main, after merging
```
Then delete `imports.tf` in a follow-up PR. A small in-place update on the first plan (policy whitespace) is fine;
anything that says **destroy** or **replace** is not: fix the `.tf` to match `bao read`, never remove `prevent_destroy`.
