# OpenTofu: Proxmox guests

`opentofu/proxmox/` describes the **boxes**: each VM and LXC on `pve-a` (.10) and `pve-b` (.11), with its CPU, RAM,
disks, NIC and start-on-boot. Resizing the worker, or rebuilding an LXC, becomes a PR + a plan you read.

What runs **inside** a guest is not here: Ansible owns the k3s nodes (OS, Tailscale, k3s), runbooks own the LXCs'
software (Postgres, OpenBao, Valkey, CouchDB).

## What it manages (live since Dec 2026)

- 4 templates (Debian 13, Ubuntu 24.04, AlmaLinux 10, Arch Linux)
- 14 guests (k3s master/worker, LXCs for Postgres, OpenBao, Valkey, CouchDB, exit-node, etc.)

All guests were imported in Dec 2026. No `imports.tf` remains.

## Day to day

```bash
source scripts/tofu-env.sh proxmox
make tofu-plan  MOD=proxmox
make tofu-apply MOD=proxmox    # only after reading the plan
```

- **Resize RAM/CPU:** edit `memory.dedicated` or `cpu` in `guests.tf`, plan, apply. VMs may need a reboot (`reboot_after_update`).
- **New guest:** write its resource in `guests.tf` (template, cloud-init IP), plan, apply. Ansible/runbook handles the inside.
- **Drift check:** if a Proxmox UI change shows up in `tofu plan`, either put it in code or let apply undo it.

## Gotchas

- Plan wants to destroy a data guest: `prevent_destroy` stops it. Read why and fix the `.tf`, never remove the guard.
- Disks: shrinking isn't possible in Proxmox. A smaller `size` means a replace: don't.
