# ⭐ THE file to edit. Every hostname that reaches the internet through the Cloudflare tunnel, and
# who may open it. tunnel.tf (route + CNAME) and access.tf (login) are built from this map.
#
#   title         the app's name in Zero Trust → Access → Applications
#   access        "owner"  = email-code login first (Access app + the owner policy)
#                 "public" = no login (the app is public on purpose, or its client can't log in)
#   public_paths  on an "owner" app: paths open to everyone (Bypass), e.g. Gatus's /healthz
#
# Where each route POINTS (service, TLS) is per machine and lives in terraform.tfvars →
# tunnel_routes; every key here needs a route there, and the other way round (checked on plan).
#
# Add a public app: one line here + one route in terraform.tfvars, then plan/apply. The CNAME,
# the route and (for "owner") the login are created together.
locals {
  public_apps = {
    deploy          = { title = "Argo CD", access = "owner", public_paths = ["healthz"] }
    pulse           = { title = "Pulse", access = "owner", public_paths = [] }
    bark            = { title = "Bark", access = "public", public_paths = [] }               # the iOS app can't do an Access login
    "public-immich" = { title = "Immich share links", access = "public", public_paths = [] } # public on purpose: share links
  }

  owner_apps = { for k, a in local.public_apps : k => a if a.access == "owner" }

  # "deploy/healthz" => { host = "deploy", path = "healthz", title = "Argo CD healthz" }
  public_paths = merge([
    for k, a in local.public_apps : {
      for p in a.public_paths : "${k}/${p}" => { host = k, path = p, title = "${a.title} ${p}" }
    }
  ]...)
}
