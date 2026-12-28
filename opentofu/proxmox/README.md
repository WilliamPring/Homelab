# opentofu/proxmox

**Owns:** the guests themselves on `pve-a` (.10) and `pve-b` (.11): each VM's and LXC's CPU, RAM, disks, NIC and
start-on-boot. Adopted one guest per PR, so this starts empty.

**Doesn't own:** what runs inside a guest (Ansible: k3s nodes; runbooks: Postgres, OpenBao, Valkey, …), the
Proxmox hosts' own setup.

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

## Files

| File | What |
|---|---|
| `guests.tf` | ⭐ One resource per adopted guest. Data-holding guests get `prevent_destroy`. |
| `providers.tf` | One provider per host (`proxmox.pve_a`, `proxmox.pve_b`), TLS verified. |

Credentials: API tokens of `tofu@pve`. The token ID (`tofu@pve!tofu`) is `pve_token_id` in `variables.tf`; only each
host's UUID is in OpenBao: `TF_VAR_pve_a_api_token`, `TF_VAR_pve_b_api_token` (`tofu-env.fields`).
