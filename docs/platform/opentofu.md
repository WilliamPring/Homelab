# OpenTofu (Cloudflare as code)

`opentofu/cloudflare/` describes part of the Cloudflare account, and OpenTofu makes Cloudflare match it. OpenTofu is the open-source fork of Terraform: same language, same providers, `tofu` instead of `terraform`.

One owner per thing: **Ansible** = the nodes, **Argo CD** = the apps, **OpenTofu** = Cloudflare. Whatever is in `opentofu/` is changed only through it. A dashboard edit to one of those things is drift, and the next `apply` undoes it.

## What it manages (today)
| Resource | What |
|---|---|
| `cloudflare_zero_trust_access_policy.owner` | Allow: only `owner_email`, after a one-time PIN. 24h session. Reusable. |
| `cloudflare_zero_trust_access_policy.everyone_bypass` | Bypass: everyone. Reusable. |
| `cloudflare_zero_trust_access_application.argocd` | `deploy.williampring.ca` → `owner` |
| `cloudflare_zero_trust_access_application.argocd_healthz` | `deploy.williampring.ca/healthz` → `everyone_bypass` (Gatus's edge check) |
| `cloudflare_dns_record.wildcard` | `*.williampring.ca` A → the master's Tailscale IP, grey cloud |

Not managed yet: see [Phase 2](#phase-2-not-in-this-change). Why Access is there at all: `docs/runbooks/cloudflare-access-argocd.md`.

## How it fits together
- **State** (OpenTofu's record of what it created) is in a private Cloudflare R2 bucket, `homelab-tofu-state`, encrypted with a passphrase before it leaves your machine (`encryption` block in `versions.tf`, enforced).
- **Secrets** are in OpenBao at `operator/opentofu`, a separate KV mount on purpose: ESO's policy reads all of `homelab/*`, and the cluster has no business holding a token that can edit Cloudflare. `source scripts/tofu-env.sh` puts them in your shell for one session.
- **Personal, non-secret values** (account id, zone id, your email, the Tailscale IP) are in `opentofu/cloudflare/terraform.tfvars`, which is gitignored because this repo is public.
- **CI** (`opentofu` job) runs `tofu fmt -check` and `tofu validate` with no credentials. It never plans or applies: **you apply by hand after merging**, like the manual-sync apps.
- **Renovate** bumps the Cloudflare provider (terraform manager) and OpenTofu itself (CI pin + `required_version`, one `opentofu` PR). Never automerged.

## First-time setup (step by step)
Do these once, in order. About 30–45 minutes. Cloudflare's menu names move around a bit; the wording below is close.

### 1. Install the tools on your Mac
```bash
brew install opentofu openbao
tofu version   # must be 1.13.12, the pin in versions.tf
```
If Homebrew has a newer `tofu`, `tofu init` refuses (exact pin). Either download the pinned build from https://github.com/opentofu/opentofu/releases/tag/v1.13.12 (`tofu_1.13.12_darwin_arm64.tar.gz`, check it against `tofu_1.13.12_SHA256SUMS`, put `tofu` on your PATH), or bump the pin in a PR (both `required_version` and `OPENTOFU_VERSION` in `.github/workflows/validate.yaml`, plus its sha256).

### 2. Zero Trust: the organization only
In the Cloudflare dashboard → **Zero Trust**:
1. Pick a team name and the **Free** plan, if you haven't yet.
2. Settings → Authentication → Login methods: **One-time PIN** is on.
3. **Don't create the Access applications or policies by hand.** OpenTofu creates them in step 9. If you already made `Argo CD` / `Argo CD healthz` (or an `owner` policy) in the dashboard, delete them now: Access → Applications (and Access → Policies) → delete. Otherwise you get duplicates. Argo is public with only its own login for the few minutes until step 9.

### 3. R2 bucket for the state
1. Dashboard → **R2 Object Storage**. If it's your first time, enable R2. The free tier (10 GB) is far more than this needs; Cloudflare may ask for a card.
2. **Create bucket** → name `homelab-tofu-state`, location Automatic, Standard storage. Leave public access off.
3. R2 → **Manage API tokens** → **Create API token** (an *Account* token is fine):
   - Permissions: **Object Read & Write**
   - Specify bucket: **only `homelab-tofu-state`**
   - TTL: forever (or set a reminder to rotate)
4. Copy the **Access Key ID** and **Secret Access Key** now. The secret is shown once.

### 4. Cloudflare API token for OpenTofu
This is a new token, separate from cert-manager's (`docs/platform/tls.md`): different job, different permissions, rotated independently.
1. Dashboard → your profile → **API Tokens** → **Create Token** → **Create Custom Token**.
2. Name: `opentofu-homelab`.
3. Permissions:
   - **Account** → **Access: Apps and Policies** → **Edit**
   - **Zone** → **DNS** → **Edit**
4. Account Resources: Include → your account. Zone Resources: Include → **Specific zone** → `williampring.ca`.
5. Create, and copy the token (shown once). Test it:
   ```bash
   curl -s -H "Authorization: Bearer <token>" https://api.cloudflare.com/client/v4/user/tokens/verify | grep -o '"status":"[a-z]*"'
   # "status":"active"
   ```

### 5. Put the secrets in OpenBao
From the LAN or Tailscale, in the repo root:
```bash
source scripts/tofu-env.sh
```
It logs you in to OpenBao (your `william` password), then stops with *operator/opentofu has no CLOUDFLARE_API_TOKEN*. That's expected: the entry doesn't exist yet, but your shell is now logged in. Enable the new mount once:
```bash
bao secrets enable -path=operator -version=2 kv     # "path is already in use" = already done
openssl rand -base64 32                              # the state passphrase → password manager FIRST
```
Then create the entry in the UI (`https://192.168.68.91:8200` → Secrets Engines → `operator/` → **Create secret**, path `opentofu`), one row per key, names exactly:

| Key | Value |
|---|---|
| `CLOUDFLARE_API_TOKEN` | the token from step 4 |
| `AWS_ACCESS_KEY_ID` | R2 Access Key ID (step 3) |
| `AWS_SECRET_ACCESS_KEY` | R2 Secret Access Key (step 3) |
| `TF_VAR_state_passphrase` | the `openssl rand` output |

The UI keeps the values out of your shell history. Run `source scripts/tofu-env.sh` again: it should now print *tofu-env: loaded …*.

⚠️ **The passphrase is the only key to the state.** Lose it and the state can't be read (the Cloudflare resources keep working, but you'd have to re-import them). Keep it in the password manager as well as OpenBao.

### 6. Fill in your values
```bash
cd opentofu/cloudflare
cp terraform.tfvars.example terraform.tfvars    # gitignored
```
Edit `terraform.tfvars`:
| Variable | Where to find it |
|---|---|
| `account_id` | Dashboard → `williampring.ca` → Overview → right column, **API** → Account ID |
| `zone_id` | Same place → Zone ID |
| `owner_email` | The address that should get the PIN |
| `master_tailscale_ip` | On the master: `tailscale ip -4` (a `100.x` address). It's also what your existing grey-cloud A records (e.g. `immich`) point at. |

### 7. Init
From the repo root, in the shell where you sourced `tofu-env.sh`:
```bash
cd opentofu/cloudflare && tofu init && cd -
```
It should end with *OpenTofu has been successfully initialized!* and mention the `s3` backend. That's R2.

### 8. Check for a hand-made wildcard record
Dashboard → `williampring.ca` → DNS → Records: is there already an `A` record named `*`?
- **No:** go to step 9.
- **Yes:** import it, or OpenTofu adds a second `*` A record next to it (two A records = DNS answers alternate between them). Get its id and import it:
  ```bash
  cd opentofu/cloudflare
  curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
    "https://api.cloudflare.com/client/v4/zones/<zone_id>/dns_records?type=A&name=*.williampring.ca" \
    | grep -o '"id":"[0-9a-f]*"' | head -1
  tofu import cloudflare_dns_record.wildcard <zone_id>/<record_id>
  cd -
  ```

### 9. Plan, then apply
```bash
make tofu-plan               # = tofu init + tofu plan -out=cloudflare.tfplan
```
The plan must say **`Plan: 5 to add, 0 to change, 0 to destroy.`**: 2 policies, 2 applications, 1 DNS record. (If you imported the wildcard in step 8: 4 to add, and maybe 1 to change, the record's comment.) Read it: `owner` has your email, the wildcard has your `100.x` IP and `proxied = false`.

Then:
```bash
make tofu-apply              # applies exactly that saved plan, then deletes it
```

### 10. Test
```bash
curl -sI https://deploy.williampring.ca/healthz | head -1   # HTTP/2 200  → Gatus stays green
curl -sI https://deploy.williampring.ca/ | head -1          # HTTP/2 302  → to <team>.cloudflareaccess.com
dig +short anything-new.williampring.ca                     # your 100.x → the wildcard works
```
Then open `https://deploy.williampring.ca` in a private window: Cloudflare asks for your email, sends a code, then Argo shows its own login. In Gatus (`status.williampring.ca`), `deploy.williampring.ca` should still be green after 5 minutes. In the Zero Trust dashboard you'll see both apps and both policies; leave them alone there.

Finally, run `make tofu-plan` once more: it should say **No changes**. That's the proof that git, state and Cloudflare agree.

### 11. Merge
Merge the PR. The docs and the code now describe what's live.

## Day to day
1. Change `opentofu/cloudflare/*.tf` on a branch, open a PR. CI runs fmt + validate.
2. Before merging, `source scripts/tofu-env.sh && make tofu-plan` on the branch and read it. Paste the plan summary in the PR if you like.
3. Merge, then from `main`: `make tofu-plan` again and `make tofu-apply`. Applying from `main` keeps what's live equal to what's merged.
4. Drift check any time: `tofu plan` → *No changes*. If it shows a change you didn't make, someone (you) edited it in the dashboard. Put that edit in code, or let the apply undo it.

Renovate PRs: the Cloudflare provider and OpenTofu bump like any other dependency. Merge, then plan/apply. A provider major (`6.x`) needs the upgrade guide first. An `opentofu` PR also needs the new linux_amd64 sha256 pasted in `validate.yaml` (the comment there has the command), and a local `brew upgrade opentofu` (or the pinned binary).

## Troubleshooting
| Symptom | Cause / fix |
|---|---|
| `tofu init`: *Unsupported OpenTofu Core version* | Your `tofu` isn't 1.13.12. Step 1. |
| `tofu init`: `403` / `AccessDenied` / `NoSuchBucket` | R2 keys wrong, or the R2 token isn't scoped to `homelab-tofu-state`, or `account_id` is wrong (it builds the R2 endpoint). |
| `tofu init`: *No value for required variable* | `terraform.tfvars` missing, or `TF_VAR_state_passphrase` not loaded. `source scripts/tofu-env.sh`. |
| *decryption failed* / *encrypted state* errors | Wrong passphrase. Use the one from the password manager. Never "fix" it by turning encryption off. |
| `403` / *Authentication error* on Access resources | The API token lacks Account → Access: Apps and Policies → Edit, or the account isn't included. |
| `403` on the DNS record | The token lacks Zone → DNS → Edit for `williampring.ca`. |
| Apply: *An identical record already exists* | A matching `*` record is already there. Step 8: import it. |
| Apply errors that the application/domain already exists, or two `Argo CD` apps show up in Zero Trust | A hand-made Access app is still there. Delete the hand-made one in the dashboard (step 2.3), then plan/apply again. |
| `tofu-env: OpenBao login failed` | Not on the LAN/Tailscale, or wrong password. |
| `tofu-env: operator/opentofu has no …` | Step 5: key missing or misspelled. |
| *Error acquiring the state lock* | Only you run this, so it's a crash leftover: `tofu force-unlock <id>` after making sure no other `tofu` is running. |

Locked out of Argo (Access misbehaving): the LAN NodePort `http://192.168.68.63:30443` skips Cloudflare. Fix the code and apply, or as break-glass delete the app in the dashboard and run `tofu apply` later to put it back.

## Undo
- One resource: delete it from the `.tf`, PR, merge, plan (shows `1 to destroy`), apply.
- Everything: `tofu destroy` from `opentofu/cloudflare`. ⚠️ That deletes the wildcard DNS record too, so every Tailscale-only hostname without its own A record stops resolving. Read the plan.
- Stop managing something but keep it in Cloudflare: `tofu state rm <address>`, then delete it from the `.tf`.

## Phase 2 (not in this change)
Left out on purpose, each for a reason:
- **The existing per-app A records** (`immich`, `grafana`, …): the wildcard already covers them, so the simplest move is to delete them by hand once `dig` shows the wildcard works, and never manage them at all. If you'd rather keep them, import each with an `import {}` block (`to = cloudflare_dns_record.<name>`, `id = "<zone_id>/<record_id>"`) and run plan until it says *No changes*.
- **The tunnel CNAMEs** (`deploy.`, `bark.`, `pulse.`) and `public-immich.`: imported the same way. They're stable and rarely change, so there's little to gain yet.
- **The tunnel's routes** (`cloudflare_zero_trust_tunnel_cloudflared_config`): this resource owns the tunnel's *whole* ingress list. Written from a guess, the first apply would replace the live routes and cut off `deploy.`, `bark.` and `public-immich.`. Do it only after reading the current config from the API (`GET /accounts/<id>/cfd_tunnel/<tunnel_id>/configurations`), writing it out exactly, importing, and getting *No changes*.
- **cert-manager's API token**: creating tokens needs a far more powerful token (User → API Tokens → Edit) in OpenTofu's hands. Not worth it for one token.
