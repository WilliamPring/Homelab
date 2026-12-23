# opentofu/openbao

**Owns:** OpenBao's setup: the `homelab/` and `operator/` KV mounts, the `approle` and `userpass` logins, the
`eso-read` and `admin` policies, and External Secrets' `eso` role.

**Doesn't own** (they'd land in state): secret values (`bao kv put/patch`), the `william` user's password, ESO's
secret-id, the unseal key and root token. Nor the LXC itself.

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

Any change to mounts, policies, auth backends, or roles: edit `main.tf`, plan, apply.
Never change them with the `bao` CLI or UI — that's drift.

## Files

| File | What |
|---|---|
| `main.tf` | ⭐ The resources: mounts, logins, policies, the `eso` role. Mounts and logins are `prevent_destroy`. |
| `providers.tf` | OpenBao's LAN address. Your own login + the pinned CA come from `tofu-env.sh openbao`. |

Credentials: none from `operator/opentofu`; it uses your OpenBao login.
