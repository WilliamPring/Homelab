# OpenTofu owns the Proxmox GUESTS: the VMs and LXCs themselves (CPU, RAM, disks, NIC, start on
# boot). What runs INSIDE them is Ansible's (OS, k3s, Tailscale) or a runbook's (Postgres, OpenBao).
# Docs: docs/platform/opentofu-proxmox.md
terraform {
  # Same range as opentofu/cloudflare; CI is the exact pin (OPENTOFU_VERSION in validate.yaml).
  required_version = "~> 1.13.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.127.0"
    }
  }

  # Same R2 bucket as cloudflare, its own key: separate state, separate lock.
  backend "s3" {
    bucket = "homelab-tofu-state"
    key    = "proxmox/terraform.tfstate"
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

  # State holds every guest's full config (IPs, MACs, SSH keys if any): encrypted, like cloudflare's.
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
