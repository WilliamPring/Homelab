# Every Tailscale-only app (*.williampring.ca) → the master's Tailscale IP, grey cloud. Orange
# can't work: Cloudflare's proxy can't reach a 100.x address. Explicit records (deploy., bark.,
# pulse., public-immich., the old per-app A records) still win over the wildcard.
resource "cloudflare_dns_record" "wildcard" {
  zone_id = var.zone_id
  name    = "*.${var.domain}"
  type    = "A"
  content = var.master_tailscale_ip
  proxied = false
  ttl     = 1 # 1 = automatic
  comment = "Managed by OpenTofu (Homelab repo, opentofu/cloudflare). Tailscale-only apps."
}
