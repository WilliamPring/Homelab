# The Cloudflare tunnel: the only way in from the internet besides grey-cloud DNS.
# Its hostnames are the keys of local.public_apps (apps.tf); where each one points is
# var.tunnel_routes (terraform.tfvars). Imported from the dashboard in Dec 2026.
#
# Change routes in code and apply, never in the dashboard: the config resource owns the WHOLE
# route list, so the next apply puts the code's list back.

resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id = var.account_id
  name       = var.tunnel_name
  config_src = "cloudflare" # routes live in Cloudflare (and so in this code), not a local config.yml
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
  config = {
    # In terraform.tfvars order, then the catch-all: unknown hostnames get a 404, never a service.
    ingress = concat(
      [for r in var.tunnel_routes : {
        hostname = "${r.hostname}.${var.domain}"
        service  = r.service
        # "No TLS Verify": the origin (NPMplus) has a cert cloudflared can't verify by IP.
        # Per route, default off. Leaving it out turned it off on the first apply (502s).
        origin_request = r.no_tls_verify ? { no_tls_verify = true } : null
      }],
      [{ service = "http_status:404" }],
    )
  }

  lifecycle {
    precondition {
      condition     = toset([for r in var.tunnel_routes : r.hostname]) == toset(keys(local.public_apps))
      error_message = "terraform.tfvars tunnel_routes and apps.tf public_apps must list the same hostnames: every public app needs a route, every route an entry in apps.tf."
    }
  }
}

# One CNAME per public app → <tunnel id>.cfargotunnel.com, orange cloud (it has to be: only
# Cloudflare's proxy can reach a tunnel).
resource "cloudflare_dns_record" "tunnel" {
  for_each = local.public_apps

  zone_id = var.zone_id
  name    = "${each.key}.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}
