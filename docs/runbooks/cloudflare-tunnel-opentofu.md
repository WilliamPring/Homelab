# Cloudflare tunnel → OpenTofu (adopt what's live, then lock `pulse.`)

The tunnel carries the four internet-facing names: `deploy.` (Argo CD), `bark.`, `pulse.` and
`public-immich.`. It was made by hand in the dashboard. This moves it into
`opentofu/cloudflare/tunnel.tf` **without changing anything in Cloudflare**: OpenTofu *imports*
the tunnel, its routes and its 4 DNS records. It also puts `pulse.` behind the same Cloudflare
Access login as Argo (`access.tf`).

`cloudflared` keeps running where it runs and NPMplus keeps doing what it does. Moving
`cloudflared` into k3s and retiring NPMplus is the next step, not this one.

## What's in code, what you fill in
| File | What |
|---|---|
| `tunnel.tf` | the tunnel, its route list (+ the 404 catch-all), one CNAME per hostname |
| `tunnel_imports.tf` | one-time `import` blocks: "these already exist, adopt them". Delete after the first apply. |
| `access.tf` | **new** `Pulse` Access app (owner policy) |
| **your** `terraform.tfvars` | the values: tunnel name + id, the routes, the 4 record ids. Gitignored, like the account id. |

From now on, change routes in `terraform.tfvars` and apply, never in the dashboard: the config
resource owns the **whole** route list, so the next apply would put the code's list back.

## Steps

### 1. Let the token manage tunnels
Cloudflare → profile → **API Tokens** → your OpenTofu token → **Edit**. In the **Account** policy
(the one with *Access: Apps and Policies → Edit*), add **Cloudflare Tunnel → Edit**.
**Update token**: the value doesn't change, nothing to do in OpenBao.

### 2. Get this branch
On the machine you run tofu from:
```bash
git fetch origin
git switch feat/cloudflare-tunnel-opentofu
source scripts/tofu-env.sh
```

### 3. Collect the values
**a. Tunnel name, id and routes**: dashboard → **Zero Trust → Networks → Tunnels** → click your
tunnel.
- Name and id are at the top (the id is a UUID like `1a2b3c4d-…`).
- **Public hostnames** tab (newer UI: *Published application routes*): note each row **top to
  bottom**, the hostname and the **Service** exactly as shown (`http://` or `https://`, IP, port).
- If a row has a **Path**, or anything set under *Additional application settings*, note that
  too and tell the chat: it needs one more line in `tunnel.tf`.
- No such tab, or a "Migrate" banner: the tunnel is *locally managed* (routes in a `config.yml`
  next to `cloudflared`). Click **Migrate** first (one click, no downtime).

**b. The 4 DNS record ids**: the dashboard doesn't show them; this prints them, from
`opentofu/cloudflare` with the secrets loaded:
```bash
ZONE=$(grep '^zone_id' terraform.tfvars | cut -d'"' -f2)
curl -s -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  "https://api.cloudflare.com/client/v4/zones/$ZONE/dns_records?type=CNAME&per_page=100" \
  | jq -r '.result[] | select(.content | endswith(".cfargotunnel.com")) | "\(.name)  \(.id)  → \(.content)"'
```
Expect 4 lines, all pointing at `<your tunnel id>.cfargotunnel.com`.

### 4. Fill in `terraform.tfvars`
Add this to your existing `opentofu/cloudflare/terraform.tfvars` (the example file has the same
block), with your values:
```hcl
tunnel_name = "<name from 3a>"
tunnel_id   = "<id from 3a>"

# top to bottom, as in the dashboard; hostname = subdomain only
tunnel_routes = [
  { hostname = "deploy",        service = "<Service column>" },
  { hostname = "bark",          service = "<Service column>" },
  { hostname = "pulse",         service = "<Service column>" },
  { hostname = "public-immich", service = "<Service column>" },
]

tunnel_dns_record_ids = {
  deploy          = "<id from 3b>"
  bark            = "<id from 3b>"
  pulse           = "<id from 3b>"
  "public-immich" = "<id from 3b>"
}
```
Reorder `tunnel_routes` to match the dashboard if it differs from the above.

### 5. Plan: imports only
```bash
cd opentofu/cloudflare
tofu plan
```
Expect:
```
Plan: 6 to import, 1 to add, 0 to change, 0 to destroy.
```
6 imports = tunnel + route list + 4 CNAMEs. The 1 add = `cloudflare_zero_trust_access_application.pulse`.

**Any `change` or `destroy`: don't apply.** Paste the plan to the chat. Usually it's a route in a
different order, a Service typed slightly differently, or a setting the dashboard had that the
code doesn't (yet). It's fixed in `terraform.tfvars`/`tunnel.tf`, never by applying.

### 6. Apply
```bash
tofu apply        # the same plan again; type yes
cd -
```
`Apply complete! Resources: 6 imported, 1 added, 0 changed, 0 destroyed.`

### 7. Check
```bash
curl -sI https://deploy.williampring.ca/healthz | head -1   # 200  (unchanged)
curl -sI https://deploy.williampring.ca/ | head -1          # 302  (unchanged: Access)
curl -sI https://pulse.williampring.ca/ | head -1           # 302  (NEW: Access login)
curl -sI https://public-immich.williampring.ca/ | head -1   # 200  (unchanged, public)
```
- `https://pulse.williampring.ca` in a private window: email code, then Pulse.
- Bark: a test push (or the next Argo deploy alert) still arrives.
- `cd opentofu/cloudflare && tofu plan && cd -` → **No changes.**

### 8. Tell the chat, then merge
After the merge, a small follow-up deletes `tunnel_imports.tf` (the blocks do nothing once
imported).

## Undo
- **Pulse login:** delete the `pulse` resource from `access.tf`, `tofu apply`.
- **Stop managing the tunnel** (leave it running): `tofu state rm` the tunnel, its config and the
  4 CNAMEs, and delete `tunnel.tf` / `tunnel_imports.tf`. Nothing in Cloudflare is touched.
- Locked out of Pulse: reach it over the LAN/Tailscale, or delete the `Pulse` app in Zero Trust.

## Later
1. A catch-all Access app on `*.williampring.ca`, so a new tunnel hostname is locked until opened.
2. `bark.`: Bypass only the paths the iOS app needs.
3. `public-immich.`: a rate-limit rule.
4. `cloudflared` in k3s (Argo, token from OpenBao), routes straight to in-cluster services, then
   retire NPMplus: one `service` edit per hostname in `terraform.tfvars`.
