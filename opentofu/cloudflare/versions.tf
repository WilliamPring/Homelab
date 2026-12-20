# OpenTofu owns the Cloudflare account's config: Access apps + policies and the wildcard DNS
# record (for now). Ansible owns the nodes, Argo owns the apps. Docs: docs/platform/opentofu.md
terraform {
  # Any 1.13.x patch, so a package-manager tofu (pacman, brew) a patch behind or ahead works.
  # CI is the exact pin (OPENTOFU_VERSION in .github/workflows/validate.yaml). A new minor
  # (1.14) is a deliberate, reviewed change here. The provider below stays exact.
  required_version = "~> 1.13.0"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.30.0"
    }
  }

  # State lives in a private Cloudflare R2 bucket (S3-compatible). Credentials: the R2 token's
  # S3 keys in AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY (scripts/tofu-env.sh exports them).
  # OpenTofu allows variables here ("early evaluation"), so the account id stays in the
  # gitignored terraform.tfvars, not in this public repo.
  backend "s3" {
    bucket = "homelab-tofu-state"
    key    = "cloudflare/terraform.tfstate"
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

  # The state holds ids, emails and anything the provider reads back: encrypt it (and saved
  # plans) before it leaves this machine. `enforced` refuses to write it unencrypted.
  # Losing the passphrase = unreadable state. It is in OpenBao (operator/opentofu) and the
  # password manager.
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
