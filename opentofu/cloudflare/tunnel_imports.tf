# ONE-TIME: adopt the tunnel that already exists (made in the dashboard) instead of creating a
# new one. The ids come from terraform.tfvars. After the first `tofu apply` these blocks do
# nothing; delete this file in a follow-up commit. docs/runbooks/cloudflare-tunnel-opentofu.md

import {
  to = cloudflare_zero_trust_tunnel_cloudflared.homelab
  id = "${var.account_id}/${var.tunnel_id}"
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared_config.homelab
  id = "${var.account_id}/${var.tunnel_id}"
}

import {
  for_each = var.tunnel_dns_record_ids
  to       = cloudflare_dns_record.tunnel[each.key]
  id       = "${var.zone_id}/${each.value}"
}
