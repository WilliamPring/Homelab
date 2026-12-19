# Cloudflare tunnel → OpenTofu (adopt what's live, then lock `pulse.`)

The tunnel carries the four internet-facing names: `deploy.` (Argo CD), `bark.`, `pulse.` and
`public-immich.`. Today the tunnel, its routes and their DNS records were made by hand in the
dashboard. This runbook moves them into `opentofu/cloudflare/tunnel.tf` **without changing
anything in Cloudflare**: OpenTofu *imports* what's live. It also puts `pulse.` behind the same
Cloudflare Access login as Argo (`access.tf`).

Everything else stays as it is: `cloudflared` keeps running where it runs, NPMplus keeps doing
what it does. Moving `cloudflared` into k3s and retiring NPMplus is the next step, not this one.

## What ends up in code
| Resource | What it is |
|---|---|
| `cloudflare_zero_trust_tunnel_cloudflared.homelab` | the tunnel itself |
| `cloudflare_zero_trust_tunnel_cloudflared_config.homelab` | its routes, hostname → service. It owns the **whole** list: from now on change routes in `tunnel.tf`, never in the dashboard, or the next apply puts the code's list back. |
| `cloudflare_dns_record.tunnel_<name>` | one CNAME per hostname → `<tunnel id>.cfargotunnel.com`, orange cloud |
| `cloudflare_zero_trust_access_application.pulse` | **new**: email-code login in front of `pulse.`, reusing the `owner` policy |

No Access app for `public-immich.` (public on purpose: share links) or `bark.` (the iOS app can't
log in; it gets its own treatment later).

## Before you start
- The OpenTofu setup works on the machine you run it from: `terraform.tfvars` filled in,
  `source scripts/tofu-env.sh` loads, `tofu plan` on `main` says **No changes**.
- `curl` and `jq` installed (`sudo pacman -S jq` / `brew install jq`).
- This branch checked out on that machine:
  ```bash
  git fetch origin
  git switch feat/cloudflare-tunnel-opentofu
  ```
  `terraform.tfvars` is gitignored, so it stays where it is when you switch.

## Steps

### 1. Let the token manage tunnels
Cloudflare → profile → **API Tokens** → your OpenTofu token → **Edit**. In the **Account** policy
(the one that already has *Access: Apps and Policies → Edit*), add:

| Permission | Level |
|---|---|
| **Cloudflare Tunnel** | **Edit** |

Keep the Zone policy (DNS → Edit, `williampring.ca`) as is. **Update token**: the value doesn't
change, so nothing to do in OpenBao.

### 2. Load the secrets
From the repo root:
```bash
source scripts/tofu-env.sh
```

### 3. Find the tunnel and write the import blocks
```bash
scripts/tofu-tunnel-adopt.sh imports
```
It prints the tunnel, its routes in order and the CNAMEs that point at it, then writes
`opentofu/cloudflare/imports.tf` (gitignored: it holds literal ids). Check the output:
- **4 hostnames**: `deploy.`, `bark.`, `pulse.`, `public-immich.`. A missing one, or one you don't
  recognise: stop and paste the output to the chat.
- The last route is the catch-all (`http_status:404`). If it isn't, note it; we fix it later in
  code.

If it says the tunnel is **locally managed**: its routes live in a `config.yml` next to
`cloudflared`. Zero Trust → Networks → Tunnels → your tunnel → **Migrate** (one click, no
downtime), then run step 3 again.

If there are several tunnels it lists them: re-run with `TUNNEL_ID=<id> scripts/tofu-tunnel-adopt.sh imports`.

### 4. Let OpenTofu write the code
```bash
cd opentofu/cloudflare
tofu plan -generate-config-out=tunnel.tf
cd -
```
OpenTofu reads each imported object from Cloudflare and writes matching HCL into `tunnel.tf`.
The plan should end with:
```
Plan: 6 to import, 1 to add, 0 to change, 0 to destroy.
```
6 imports = tunnel + routes + 4 CNAMEs (if the script found a different number of CNAMEs, use its
count); the 1 add = the Pulse Access app. Nothing is applied yet.

If the plan **errors** instead (the generator sometimes writes a field the provider then rejects),
`tunnel.tf` is still written: paste the error to the chat, and don't apply.

### 5. Tidy the generated file
```bash
scripts/tofu-tunnel-adopt.sh tidy
```
It replaces the literal account, zone and tunnel ids with `var.account_id`, `var.zone_id` and a
reference to the tunnel, adds a header, and runs `tofu fmt`. It refuses (and shows the lines) if
any id is left, because this repo is public.

### 6. Plan again: imports only
```bash
cd opentofu/cloudflare
tofu plan
```
Still **`6 to import, 1 to add, 0 to change, 0 to destroy`**, and the add is
`cloudflare_zero_trust_access_application.pulse`.

**Any `change` or `destroy`: don't apply.** Paste the plan to the chat. The usual cause is a field
the generator wrote differently from what the API returns; it's fixed in `tunnel.tf`, never by
applying.

### 7. Apply
```bash
tofu apply        # shows the same plan; type yes
cd -
```
`Apply complete! Resources: 6 imported, 1 added, 0 changed, 0 destroyed.`

### 8. Check
```bash
curl -sI https://deploy.williampring.ca/healthz | head -1   # 200  (unchanged)
curl -sI https://deploy.williampring.ca/ | head -1          # 302  (unchanged: Access)
curl -sI https://pulse.williampring.ca/ | head -1           # 302  (NEW: Access login)
curl -sI https://public-immich.williampring.ca/ | head -1   # 200  (unchanged, public)
```
- Open `https://pulse.williampring.ca` in a private window: email code, then Pulse.
- Bark: send yourself a test push (or wait for the next Argo deploy alert). Its route didn't change.
- Gatus: everything still green.

### 9. Drop the import blocks, confirm nothing drifts
```bash
rm opentofu/cloudflare/imports.tf
cd opentofu/cloudflare && tofu plan && cd -     # No changes.
```

### 10. Commit `tunnel.tf` to this branch
```bash
git status --short       # expect: ?? opentofu/cloudflare/tunnel.tf  (and NOT imports.tf / tfvars)
grep -nE '[0-9a-f]{32}' opentofu/cloudflare/tunnel.tf    # must print nothing
git add opentofu/cloudflare/tunnel.tf
git commit -m "feat(opentofu): adopt the Cloudflare tunnel (routes + CNAMEs)"
git push
```
Then tell the chat: `tunnel.tf` gets a review (it's generated, so it may carry defaults worth
trimming) before you merge.

## Undo
- **Pulse login:** delete the `pulse` resource from `access.tf`, `tofu apply`.
- **Un-adopt the tunnel** (stop managing it, leave it running): `tofu state rm` each tunnel
  resource and CNAME, delete `tunnel.tf`. Nothing in Cloudflare is touched.
- Locked out of Pulse: use it over the LAN/Tailscale, or delete the `Pulse` app in Zero Trust.

## Later (not in this PR)
1. A catch-all Access app on `*.williampring.ca`, so a new tunnel hostname is locked until opened.
2. `bark.`: Bypass only the paths the iOS app needs.
3. `public-immich.`: a rate-limit rule (one is free).
4. `cloudflared` in k3s (Argo, token from OpenBao), routes straight to in-cluster services, then
   retire NPMplus. With the routes in code that's an edit to `tunnel.tf` per hostname.
