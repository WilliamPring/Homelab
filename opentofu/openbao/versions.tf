# OpenTofu owns OpenBao's CONFIGURATION: KV mounts, policies, auth methods and ESO's AppRole role.
# Never secret VALUES (those stay `bao kv put/patch`), never unseal keys or the root token.
# Docs: docs/platform/opentofu-openbao.md
terraform {
  # Same range as opentofu/cloudflare; CI is the exact pin (OPENTOFU_VERSION in validate.yaml).
  required_version = "~> 1.13.0"

  required_providers {
    # The Vault provider talks to OpenBao: same API. Pinned exactly; Renovate bumps it.
    vault = {
      source  = "hashicorp/vault"
      version = "5.14.0"
    }
  }

  # Same R2 bucket as cloudflare, its own key: separate state, separate lock.
  backend "s3" {
    bucket = "homelab-tofu-state"
    key    = "openbao/terraform.tfstate"
    region = "auto"
    endpoints = {
      s3 = "https://${var.account_id}.r2.cloudflarestorage.com"
    }
    use_path_style              = true
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }

  # State holds policy text, mount settings and ESO's role-id (not its secret-id): encrypted, like cloudflare's.
  encryption {
    key_provider "pbkdf2" "main" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "main" {
      keys = key_provider.pbkdf2.main
    }
    state {
      method   = method.aes_gcm.main
      enforced = true
    }
    plan {
      method   = method.aes_gcm.main
      enforced = true
    }
  }
}
