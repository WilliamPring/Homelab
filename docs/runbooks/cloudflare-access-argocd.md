# Cloudflare Access in front of Argo CD

`https://deploy.williampring.ca` is reachable from the whole internet (Cloudflare tunnel → NPMplus → Argo's NodePort). Argo can deploy anything to the cluster, so its own login shouldn't be the only thing in front of it. Cloudflare Access adds a login at Cloudflare's edge: a request without a valid Access session never reaches the tunnel.

Nothing in the cluster changes, and there's nothing to sync: this is all configured in the Cloudflare dashboard. Menu names shift a little between Cloudflare UI versions.

## What you end up with
| Path | Who gets through |
|---|---|
| `deploy.williampring.ca/*` | Only your email, after a one-time code (Cloudflare), then Argo's own login |
| `deploy.williampring.ca/healthz` | Everyone (Bypass). Gatus's edge check needs it; it only says "Argo is up". |

## Setup
1. **Zero Trust, first time only.** Cloudflare dashboard → **Zero Trust** (`one.dash.cloudflare.com`). Pick a team name and the **Free** plan (up to 50 users). It may ask for a card even on Free.
2. **Login method.** Settings → Authentication → Login methods: make sure **One-time PIN** is on (it usually is by default). Cloudflare emails a code; there's no other account to manage, and nothing depends on the homelab being up.
3. **Protect Argo.** Access → Applications → **Add an application → Self-hosted**:
   - Application name: `Argo CD`
   - Domain: `deploy.williampring.ca`, no path
   - Session duration: `24 hours` (longer means fewer prompts on the phone)
   - Policy: name `owner`, action **Allow**, Include → **Emails** → your own email address
   - Save.
4. **Keep the Gatus check working.** Add a **second** self-hosted application:
   - Application name: `Argo CD healthz`
   - Domain: `deploy.williampring.ca`, path `healthz`
   - Policy: name `gatus`, action **Bypass**, Include → **Everyone**
   - Save.

   Without this, Gatus's `deploy.williampring.ca` check is redirected to the login page and alerts. Cloudflare applies the most specific path, so only `/healthz` is open.

## Test
```bash
curl -sI https://deploy.williampring.ca/healthz | head -1   # HTTP/2 200  → Gatus stays green
curl -sI https://deploy.williampring.ca/ | head -1          # HTTP/2 302  → to <team>.cloudflareaccess.com
```
Then open `https://deploy.williampring.ca` in a private window: Cloudflare asks for your email and sends a code, then Argo shows its own login. Check that `deploy.williampring.ca` in Gatus (`status.williampring.ca`) is still green after 5 minutes.

## Day to day
- **Bark deploy alerts:** tapping one opens the Cloudflare login once per session, then Argo.
- **LAN fallback** `http://192.168.68.63:30443` doesn't go through Cloudflare, so it's unaffected.
- **Argo CLI** against `deploy.williampring.ca`: run `cloudflared access login https://deploy.williampring.ca` first. On the LAN, use the NodePort instead.
- **New device or a lost session:** just log in again with a new code.

## Gotchas
- Gatus `deploy.williampring.ca` red with a 3xx: the Bypass application for `/healthz` is missing or its path is wrong. (A 3xx could also mean `server.insecure` was wiped. If `/healthz` redirects to `cloudflareaccess.com`, it's Access; if it redirects to `https://`, it's Argo.)
- No code arrives: check spam, and that the email in the Allow policy is exactly the one you typed.
- Locked out of Cloudflare Access: use the LAN NodePort, or remove the application in the Zero Trust dashboard.
- Pocket ID as the login instead of email codes: Cloudflare's servers would need to reach Pocket ID from the internet, and `id.williampring.ca` is Tailscale-only. Not possible without publishing it through the tunnel.

## Undo
Zero Trust → Access → Applications → delete both `Argo CD` applications. Argo is then public with only its own login again.
