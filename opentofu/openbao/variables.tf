variable "account_id" {
  description = "Cloudflare account id: only for the R2 state bucket's endpoint. terraform.tfvars (gitignored)."
  type        = string
}

variable "state_passphrase" {
  description = "Encrypts state and plans. TF_VAR_state_passphrase from operator/opentofu (scripts/tofu-env.sh)."
  type        = string
  sensitive   = true
}
