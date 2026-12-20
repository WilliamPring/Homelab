# Cloudflare Access in front of Argo CD (deploy.williampring.ca, the only internet-facing admin UI).
# Why and how to test: docs/runbooks/cloudflare-access-argocd.md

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

resource "cloudflare_zero_trust_access_application" "argocd" {
  account_id       = var.account_id
  name             = "Argo CD"
  type             = "self_hosted"
  session_duration = "24h"
  destinations = [
    { type = "public", uri = "deploy.${var.domain}" },
  ]
  policies = [
    { id = cloudflare_zero_trust_access_policy.owner.id, precedence = 1 },
  ]
  app_launcher_visible = false
}

# Gatus's edge check (and nothing else useful) needs /healthz without a login. Cloudflare uses
# the most specific path, so only this path is open; it only says "Argo is up".
resource "cloudflare_zero_trust_access_application" "argocd_healthz" {
  account_id = var.account_id
  name       = "Argo CD healthz"
  type       = "self_hosted"
  destinations = [
    { type = "public", uri = "deploy.${var.domain}/healthz" },
  ]
  policies = [
    { id = cloudflare_zero_trust_access_policy.everyone_bypass.id, precedence = 1 },
  ]
  app_launcher_visible = false
}

# Pulse (pulse.williampring.ca) reaches the internet through the Cloudflare tunnel, like Argo.
# An admin/monitoring UI, so the same "owner only" policy. No Gatus check goes through it.
resource "cloudflare_zero_trust_access_application" "pulse" {
  account_id       = var.account_id
  name             = "Pulse"
  type             = "self_hosted"
  session_duration = "24h"
  destinations = [
    { type = "public", uri = "pulse.${var.domain}" },
  ]
  policies = [
    { id = cloudflare_zero_trust_access_policy.owner.id, precedence = 1 },
  ]
  app_launcher_visible = false
}
