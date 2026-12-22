# Values go in the gitignored terraform.tfvars (copy terraform.tfvars.example). None of them is
# a secret, but this repo is public and they are personal. The one secret, state_passphrase,
# comes from OpenBao through TF_VAR_state_passphrase (scripts/tofu-env.sh).

variable "account_id" {
  description = "Cloudflare account id (dashboard → any zone → Overview, right column)."
  type        = string
}

variable "zone_id" {
  description = "Zone id of williampring.ca (dashboard → williampring.ca → Overview, right column)."
  type        = string
}

variable "domain" {
  description = "The zone's domain."
  type        = string
  default     = "williampring.ca"
}

variable "owner_email" {
  description = "The only address allowed through Cloudflare Access (gets the one-time PIN)."
  type        = string
}

variable "master_tailscale_ip" {
  description = "The k3s master's Tailscale IPv4 (`tailscale ip -4` on the master). The wildcard record points here."
  type        = string
}

variable "state_passphrase" {
  description = "Encrypts the state and plans. From OpenBao operator/opentofu via TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}

# ── The tunnel (tunnel.tf). Zero Trust → Networks → Tunnels → your tunnel. ─────────────────────

variable "tunnel_name" {
  description = "The tunnel's name, exactly as in the dashboard."
  type        = string
}

variable "tunnel_routes" {
  description = "Where each public app (apps.tf) points: subdomain (no domain) + service URL, in route order."
  type = list(object({
    hostname      = string
    service       = string
    no_tls_verify = optional(bool, false) # the dashboard's "No TLS Verify" (route → Additional application settings → TLS)
  }))

  validation {
    condition     = length(var.tunnel_routes) > 0 && alltrue([for r in var.tunnel_routes : !strcontains(r.hostname, ".")])
    error_message = "tunnel_routes: at least one route, and hostname is the subdomain only (\"deploy\", not \"deploy.williampring.ca\")."
  }
}
