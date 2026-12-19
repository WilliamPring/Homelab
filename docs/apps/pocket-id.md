# Pocket ID

Passkey-only sign-in (OIDC provider) for the homelab apps. `https://id.williampring.ca` (Tailscale only, no NodePort).

- Manifests: `kubernetes/apps/apps/pocket-id/`, namespace `apps`. Manual sync (not on the auto-sync allow-list). Renovate PRs carry the `db-migration` label.
- Database: the external Postgres LXC `192.168.68.7`, role and DB `pocketid`. Users, passkeys, OIDC clients and the signing key all live there, so they survive a cluster rebuild.
- Storage: uploads (logos, profile pictures) on a small local-path PVC. Cache and `/tmp` are emptyDirs.
- Secret: OpenBao `homelab/pocket-id` → `ENCRYPTION_KEY`, `DB_CONNECTION_STRING`
- Image v3 is distroless and runs as uid 65532 with a read-only root filesystem.

## Setup
1. Postgres LXC, as root: `sh postgres-app-setup.sh pocketid` (from `scripts/`). Note the password it prints. The name has no dash because the script only allows `[a-z0-9_]`.
2. OpenBao, both keys **before** syncing:
   ```bash
   bao kv put homelab/pocket-id \
     ENCRYPTION_KEY="$(openssl rand -base64 32)" \
     DB_CONNECTION_STRING='postgres://pocketid:<password>@192.168.68.7:5432/pocketid'
   ```
   Keep `ENCRYPTION_KEY` forever: changing it makes the stored secrets unreadable.
3. Cloudflare DNS: `id` → master's Tailscale IP, grey cloud.
4. Sync in Argo. **Open `https://id.williampring.ca` right away**: the first visitor becomes admin. Register your passkey (iPhone Face ID works), then add a second one (Mac or a security key) so losing one device doesn't lock you out.
5. Settings: turn off self sign-up, and set the app name and logo if you like.

## Connecting an app
In Pocket ID: OIDC Clients → Add. Callback URL from the app's docs, then copy the client ID and secret into the app's OpenBao entry and its `externalsecret.yaml`. Issuer URL: `https://id.williampring.ca`.

| App | OIDC | Notes |
|---|---|---|
| Grafana | Yes | `auth.generic_oauth` in `kube-prometheus-stack/values.yaml` |
| Argo CD | Yes | `oidc.config` in `argocd-cm` (bootstrap, applied by hand) |
| Immich | Yes | Administration → Authentication → OAuth |
| Kavita, Calibre-Web | Check first | Confirm support in the running version before wiring |
| Navidrome | No | Web UI only via forward-auth + `ND_EXTAUTH_*`; Subsonic apps keep Navidrome's password |
| Suwayomi | No | Basic auth only (Paperback needs it) |
| Wealthfolio | No | Its own password hash |

Apps with no login of their own (Homepage, Gatus) would need a forward-auth proxy in front (for example oauth2-proxy). Pocket ID doesn't do that by itself.

**Check with the first client:** apps fetch `https://id.williampring.ca/.well-known/openid-configuration` from inside the cluster. That name resolves to the master's Tailscale IP, so the pod's node must reach it. If the app's logs show a timeout there, that's the cause.

## Backups
Everything that matters is in the `pocketid` Postgres database, covered by however the Postgres LXC is backed up. Lost passkeys: an admin can issue a one-time login link (Users → … → Login code).

## Gotchas
- Pod exits with `failed to ping Postgres database`: wrong password or host in `DB_CONNECTION_STRING`, or the `pg_hba` line is missing (re-run the setup script). If it complains about SSL, add `?sslmode=disable` to the URL.
- `CreateContainerConfigError`: a key is missing in `homelab/pocket-id`, or OpenBao is sealed.
- Passkey prompt fails or never appears: `APP_URL` must match the address bar exactly (`https://id.williampring.ca`, no trailing path).
- Wrong client IP in the audit log: `TRUST_PROXY` must cover the pod network (`10.42.0.0/16`).
