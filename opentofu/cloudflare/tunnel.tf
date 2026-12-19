# The Cloudflare tunnel: the only way in from the internet besides grey-cloud DNS.
# deploy. (Argo CD), bark., pulse., public-immich. → cloudflared → NPMplus → the service.
# Runbook: docs/runbooks/cloudflare-tunnel-opentofu.md
#
# The values (tunnel id/name, each route's target, the DNS record ids) are in the gitignored
# terraform.tfvars, like the account id: this repo is public. Change routes THERE and apply,
# never in the dashboard: the config resource owns the WHOLE route list.

resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id = var.account_id
  name       = var.tunnel_name
  config_src = "cloudflare" # routes live in Cloudflare (and so in this code), not a local config.yml
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
  config = {
    # Same order as the dashboard's "Public hostnames" list, then the catch-all that every
    # remotely-managed tunnel ends with: unknown hostnames get a 404, never a service.
    ingress = concat(
      [for r in var.tunnel_routes : { hostname = "${r.hostname}.${var.domain}", service = r.service }],
      [{ service = "http_status:404" }],
    )
  }
}

# One CNAME per tunnel hostname → <tunnel id>.cfargotunnel.com, orange cloud (it has to be: only
# Cloudflare's proxy can reach a tunnel).
resource "cloudflare_dns_record" "tunnel" {
  for_each = var.tunnel_dns_record_ids
  zone_id  = var.zone_id
  name     = "${each.key}.${var.domain}"
  type     = "CNAME"
  content  = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied  = true
  ttl      = 1
}
