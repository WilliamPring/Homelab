# Cloudflare Access: the login in front of the tunnel hostnames. WHICH apps get it is decided in
# apps.tf; this file only says how. Why and how to test: docs/runbooks/cloudflare-access-argocd.md

# Reusable policies: defined once, attached to apps by id.
resource "cloudflare_zero_trust_access_policy" "owner" {
  account_id       = var.account_id
  name             = "owner"
  decision         = "allow"
  session_duration = "24h"
  include = [
    { email = { email = var.owner_email } },
  ]
}

resource "cloudflare_zero_trust_access_policy" "everyone_bypass" {
  account_id = var.account_id
  name       = "everyone-bypass"
  decision   = "bypass"
  include = [
    { everyone = {} },
  ]
}

# One login per "owner" app in apps.tf (today: Argo CD, Pulse).
resource "cloudflare_zero_trust_access_application" "app" {
  for_each = local.owner_apps

  account_id       = var.account_id
  name             = each.value.title
  type             = "self_hosted"
  session_duration = "24h"
  destinations = [
    { type = "public", uri = "${each.key}.${var.domain}" },
  ]
  policies = [
    { id = cloudflare_zero_trust_access_policy.owner.id, precedence = 1 },
  ]
  app_launcher_visible = false
}

# The paths an "owner" app opens to everyone (today: deploy./healthz for Gatus's edge check).
# Cloudflare uses the most specific path, so only that path skips the login.
resource "cloudflare_zero_trust_access_application" "public_path" {
  for_each = local.public_paths

  account_id = var.account_id
  name       = each.value.title
  type       = "self_hosted"
  destinations = [
    { type = "public", uri = "${each.value.host}.${var.domain}/${each.value.path}" },
  ]
  policies = [
    { id = cloudflare_zero_trust_access_policy.everyone_bypass.id, precedence = 1 },
  ]
  app_launcher_visible = false
}
