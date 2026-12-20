# ONE-TIME (Dec 2026 reorganization): the Access apps went from one resource per app to the
# for_each maps in access.tf. These blocks tell OpenTofu "same object, new address", so the plan
# moves them in the state instead of deleting and recreating them in Cloudflare.
# After the apply that records the moves, delete this file.

moved {
  from = cloudflare_zero_trust_access_application.argocd
  to   = cloudflare_zero_trust_access_application.app["deploy"]
}

moved {
  from = cloudflare_zero_trust_access_application.pulse
  to   = cloudflare_zero_trust_access_application.app["pulse"]
}

moved {
  from = cloudflare_zero_trust_access_application.argocd_healthz
  to   = cloudflare_zero_trust_access_application.public_path["deploy/healthz"]
}
