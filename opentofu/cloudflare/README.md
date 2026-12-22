# opentofu/cloudflare

**Owns:** the Cloudflare tunnel's route list, one CNAME per public app, the Access apps + policies (email-code
login in front of Argo CD and Pulse), and the `*.williampring.ca` wildcard → the master's Tailscale IP.
**Doesn't own:** other DNS records, the Cloudflare account itself, the tunnel's connector (`cloudflared`).

| File | What |
|---|---|
| `apps.tf` | ⭐ The one to edit: every public hostname and who may open it (`owner` / `public`). |
| `access.tf` | Logins built from `apps.tf`: the `owner` and `everyone-bypass` policies, one Access app per owner app. |
| `tunnel.tf` | The tunnel's routes (from `tunnel_routes` in `terraform.tfvars`) and one CNAME per app. |
| `dns.tf` | The wildcard record. |
| `moved.tf` | One-time renames from the Dec 2026 reorganization. Delete after the apply that records them. |
| `outputs.tf` | `argocd_access_aud`, the Argo CD Access app's audience tag. |

Credentials: `CLOUDFLARE_API_TOKEN` (`tofu-env.fields`). Doc: `docs/platform/opentofu.md`.
