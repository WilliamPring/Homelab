# opentofu/openbao

**Owns:** OpenBao's setup: the `homelab/` and `operator/` KV mounts, the `approle` and `userpass` logins, the
`eso-read` and `admin` policies, and External Secrets' `eso` role.
**Doesn't own** (they'd land in state): secret values (`bao kv put/patch`), the `william` user's password, ESO's
secret-id, the unseal key and root token. Nor the LXC itself.

| File | What |
|---|---|
| `main.tf` | ⭐ The resources: mounts, logins, policies, the `eso` role. Mounts and logins are `prevent_destroy`. |
| `providers.tf` | OpenBao's LAN address. Your own login + the pinned CA come from `tofu-env.sh openbao`. |
| `imports.tf` | One-time adoption of the hand-made setup. Delete after the first apply. |

Credentials: none from `operator/opentofu`; it uses your OpenBao login. Doc: `docs/platform/opentofu-openbao.md`.
