variable "account_id" {
  description = "Cloudflare account id: only for the R2 state bucket's endpoint. terraform.tfvars (gitignored)."
  type        = string
}

variable "state_passphrase" {
  description = "Encrypts state and plans. TF_VAR_state_passphrase from operator/opentofu (scripts/tofu-env.sh)."
  type        = string
  sensitive   = true
}

# A Proxmox API token is '<token id>=<secret>'. The ID says who Tofu acts as and is not a secret, so
# it lives here, the same on both hosts. Only the UUIDs (what `pveum user token add` printed
# once) live in OpenBao. providers.tf joins them.
variable "pve_token_id" {
  description = "The API token's ID on both hosts: '<user>@<realm>!<token name>'. Not a secret."
  type        = string
  default     = "tofu@pve!tofu"
}

variable "pve_a_api_token" {
  description = "pve-a's API token, ONLY the UUID. TF_VAR_pve_a_api_token from operator/opentofu."
  type        = string
  sensitive   = true
  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.pve_a_api_token))
    error_message = "TF_VAR_pve_a_api_token must be only the token's UUID, without 'tofu@pve!tofu='."
  }
}

variable "pve_b_api_token" {
  description = "pve-b's API token, ONLY the UUID. TF_VAR_pve_b_api_token from operator/opentofu."
  type        = string
  sensitive   = true
  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.pve_b_api_token))
    error_message = "TF_VAR_pve_b_api_token must be only the token's UUID, without 'tofu@pve!tofu='."
  }
}
