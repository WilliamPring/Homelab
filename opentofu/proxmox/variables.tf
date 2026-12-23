variable "account_id" {
  description = "Cloudflare account id: only for the R2 state bucket's endpoint. terraform.tfvars (gitignored)."
  type        = string
}

variable "state_passphrase" {
  description = "Encrypts state and plans. TF_VAR_state_passphrase from operator/opentofu (scripts/tofu-env.sh)."
  type        = string
  sensitive   = true
}

variable "pve_a_api_token" {
  description = "pve-a API token, 'tofu@pve!tofu=<uuid>'. TF_VAR_pve_a_api_token from operator/opentofu."
  type        = string
  sensitive   = true
}

variable "pve_b_api_token" {
  description = "pve-b API token, 'tofu@pve!tofu=<uuid>'. TF_VAR_pve_b_api_token from operator/opentofu."
  type        = string
  sensitive   = true
}
