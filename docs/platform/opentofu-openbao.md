# OpenTofu: OpenBao configuration

`opentofu/openbao/` manages how OpenBao is **set up**: the `homelab/` and `operator/` mounts, the `approle` and
`userpass` logins, the `eso-read` and `admin` policies, and ESO's `eso` role. Change those here, not with `bao`.

Not here, because they'd land in state: secret values (`bao kv put/patch`), the `william` password, ESO's
secret-id, the unseal key and root token ([`openbao.md`](openbao.md)).

## What it manages (live since Dec 2026)

- KV v2 mounts: `homelab` (app secrets) and `operator` (person-only secrets)
- Auth backends: `approle` (for ESO) and `userpass` (for you)
- Policies: `eso-read` (homelab/*) and `admin` (all)
- AppRole: ESO's `eso` role

All 7 resources were imported on first apply. No `imports.tf` remains.

## Day to day

```bash
source scripts/tofu-env.sh openbao
make tofu-plan  MOD=openbao
make tofu-apply MOD=openbao    # only after reading the plan
```

Any change to mounts, policies, auth backends, or roles: edit the `.tf` files, plan, apply.
Never change them with the `bao` CLI or UI — that's drift.
