# OpenBao (secrets)

Every app secret lives in OpenBao. External Secrets Operator (ESO) copies it into a normal Kubernetes Secret.
Git holds key names only, never values.

- UI: `https://192.168.68.91:8200`, method Username, user `william`
- Mount: KV v2 at `homelab/`, one entry per app (`homelab/<app>`)
- Mount: KV v2 at `operator/`, for secrets only a person uses, never the cluster. ESO's `eso-read` policy covers `homelab/*` only, so it can't read these.
  `operator/opentofu` holds `CLOUDFLARE_API_TOKEN`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` (R2 state bucket) and `TF_VAR_state_passphrase`,
  loaded by `source scripts/tofu-env.sh` (`docs/platform/opentofu.md`). The passphrase is also in the password manager: without it the state can't be read.
- Unlock key + root token: `/etc/openbao/openbao.env` on the LXC, and in the password manager

## Where it runs
- Proxmox LXC `openbao`, `192.168.68.91:8200`, Debian 13, installed with the community script `ct/openbao.sh`.
- Outside k3s on purpose: a cluster rebuild must not take its own secret store with it.
- Reach it over the LAN or Tailscale. Never through the Cloudflare tunnel / NPMplus.
- It auto-unseals on start (systemd drop-in runs `bao operator unseal ${BAO_UNSEAL_KEY}`).
- Self-signed cert, valid 10 years, SANs `IP:192.168.68.91,IP:127.0.0.1,DNS:openbao,DNS:localhost`. Gatus warns 30 days before expiry.

Root shell in the LXC console:
```bash
source /etc/openbao/openbao.env && export BAO_TOKEN="$BAO_ROOT_TOKEN"
```

## Add or change a secret
Add the key to OpenBao **before** syncing the app. ESO writes the Secret only when every key it lists exists. One missing key and that app's whole Secret stops updating.

UI:
1. Secrets Engines → `homelab/` → Create secret → path = app name (no `homelab/` prefix).
2. One row per key. Names must match the app's `externalsecret.yaml` exactly.
3. Save. To change a value later: open the entry → Create new version → edit → Save.

Random value: Tools → Random → 32 bytes, base64. Hashes (e.g. Argon2) are made on your own machine, never on a website.

CLI:
```bash
bao kv put   homelab/<app> KEY1=… KEY2=…    # writes the WHOLE entry: keys you leave out are deleted
bao kv patch homelab/<app> KEY1=…           # changes one key, keeps the rest
bao kv get   homelab/<app>                  # add -version=N for an old one
bao kv rollback -version=N homelab/<app>
```

ESO re-reads every hour. To push it now and pick it up (env vars are only read at start):
```bash
kubectl -n <ns> annotate externalsecret <app>-secret force-sync=$(date +%s) --overwrite
kubectl -n <ns> rollout restart deploy/<app>
```

New key for an app: add it in OpenBao, then add to `externalsecret.yaml`:
```yaml
    - secretKey: NEW_KEY
      remoteRef: { key: <app>, property: NEW_KEY }
```
New app: copy `kubernetes/apps/apps/wealthfolio/externalsecret.yaml`, change name/namespace/path/keys, list it in `resources:`.
CI (`check-conventions.sh`) checks every `secretKeyRef` against these key names.

## Cluster side (External Secrets)
- `kubernetes/apps/external-secrets/external-secrets/`: ESO Helm chart (pinned) + `rules.yaml` (alert `ExternalSecretNotSynced` → Bark after 15 min). Needs ServerSideApply (big CRDs).
- `kubernetes/apps/external-secrets/external-secrets-store/`: ClusterSecretStore `openbao` + `openbao-ca.yaml` (OpenBao's public cert, pinned).
- `openbao-approle` Secret in `external-secrets`: ESO's role-id + secret-id. Made by hand, never in git.
- `scripts/openbao-import.sh`: copies a live cluster Secret into OpenBao (`--dry-run` shows key names only).

ESO logs in with AppRole `eso` (policy `eso-read`: read `homelab/data/*`, read/list `homelab/metadata/*`; token TTL 1h).

Rebuild order after a cluster wipe:
1. Sync `external-secrets`, wait for 3 pods Ready.
2. Re-create the login:
   ```bash
   # in the LXC (root shell above)
   bao read -field=role_id auth/approle/role/eso/role-id; echo
   bao write -f -field=secret_id auth/approle/role/eso/secret-id; echo
   # where kubectl works
   read -rs -p "role-id: " RID; echo; read -rs -p "secret-id: " SID; echo
   kubectl -n external-secrets create secret generic openbao-approle \
     --from-literal=role-id="$RID" --from-literal=secret-id="$SID"; unset RID SID
   ```
3. Sync `external-secrets-store`. `kubectl get clustersecretstore openbao` → Valid.
4. Sync the apps.

## Setup
Mounts, policies, auth backends and ESO's role are code in `opentofu/openbao/` ([`opentofu/openbao/README.md`](../../opentofu/openbao/README.md)).
The `william` user is not: the module logs in AS that user, and its password would land in state.

On a **fresh** OpenBao (rebuild), bootstrap just enough by hand for OpenTofu to log in, then let it do the rest. As
root, on the LXC:
```bash
bao auth enable userpass
bao policy write admin - <<'EOF'
path "*" { capabilities = ["create", "read", "update", "delete", "list", "sudo"] }
EOF
read -rs -p "Password: " PW; echo
bao write auth/userpass/users/william password="$PW" token_policies=admin; unset PW
bao secrets enable -path=operator -version=2 kv   # tofu-env.sh reads the state credentials from here
```
Put the `operator/opentofu` fields back (from your password manager / backup), then from your machine:
`source scripts/tofu-env.sh openbao`, `make tofu-plan MOD=openbao`. The plan must **import** `userpass`, `admin` and
`operator` (keep or re-add only those three blocks in `imports.tf`; an import block for something that doesn't exist
fails) and **create** the rest. Revoke the root token afterwards.

Regenerate the cert (then paste the new public cert into `openbao-ca.yaml`, indented 4 spaces, and sync `external-secrets-store`):
```bash
CERT=$(grep -oP 'tls_cert_file\s*=\s*"\K[^"]+' /etc/openbao/openbao.hcl)
KEY=$(grep -oP 'tls_key_file\s*=\s*"\K[^"]+' /etc/openbao/openbao.hcl)
cp -p "$CERT" "$CERT.bak"; cp -p "$KEY" "$KEY.bak"
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=openbao" \
  -addext "subjectAltName=IP:192.168.68.91,IP:127.0.0.1,DNS:openbao,DNS:localhost" \
  -keyout "$KEY" -out "$CERT"
chown --reference="$CERT.bak" "$CERT"; chmod --reference="$CERT.bak" "$CERT"
chown --reference="$KEY.bak" "$KEY";   chmod --reference="$KEY.bak" "$KEY"
systemctl restart openbao && sleep 3 && bao status | grep -E 'Sealed|Initialized'
```

## Backups
- Proxmox backs up the LXC, including `openbao.env`, so a restore unseals itself. Treat those backups as secret.
- Lost `openbao.env` too: `bao operator unseal <key from password manager>`.
- Lost the unlock key everywhere: the data is gone.
- Lost the admin password: log in with the root token, `bao write auth/userpass/users/william password=…`.

## Known debt
- Suwayomi's login and the Bark device key are still inline in git. That's the owner's choice while testing. Leave them unless asked.
- `sops-age` Secret in `argocd` is unused: `sudo k3s kubectl -n argocd delete secret sops-age`.
- Karakeep's two values were once cleartext in git history. Rotate them with `bao kv patch` + restart.

## Gotchas
- `Vault is sealed`: auto-unseal didn't run. `systemctl status openbao`, `journalctl -u openbao`, or unseal by hand.
- `x509: certificate signed by unknown authority`: `openbao-ca.yaml` doesn't match the cert OpenBao serves.
- `x509: … not 192.168.68.91`: the cert is missing the IP SAN. Regenerate it.
- `secrets "openbao-approle" not found`: login Secret missing or in the wrong namespace (must be `external-secrets`).
- `invalid role or secret ID`: mint a new secret-id and re-create `openbao-approle`.
- `property … not found`: that key isn't in OpenBao. `bao kv get homelab/<app>`.
- `get externalsecret` → `No resources found`: Argo synced an older revision. Refresh, then Sync with Prune.
- `openbao-import.sh` on the master needs `KUBECTL="sudo k3s kubectl"`.
- OpenBao down doesn't break running apps. Existing Secrets stay; only changes wait.
