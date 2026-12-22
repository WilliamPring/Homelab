variable "account_id" {
  description = "Cloudflare account id, for the R2 state endpoint (terraform.tfvars)."
  type        = string
}

variable "state_passphrase" {
  description = "Encrypts state and plans (TF_VAR_state_passphrase, from scripts/tofu-env.sh)."
  type        = string
  sensitive   = true
}
