# OpenBao's configuration (not its secrets). Docs: docs/platform/opentofu-openbao.md
terraform {
  required_version = "~> 1.13.0"

  required_providers {
    vault = {
      source  = "hashicorp/vault" # speaks OpenBao's API
      version = "5.14.0"
    }
  }

  # Same R2 bucket and encryption as opentofu/cloudflare, its own key.
  backend "s3" {
    bucket                      = "homelab-tofu-state"
    key                         = "openbao/terraform.tfstate"
    region                      = "auto"
    endpoints                   = { s3 = "https://${var.account_id}.r2.cloudflarestorage.com" }
    use_path_style              = true
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }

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
