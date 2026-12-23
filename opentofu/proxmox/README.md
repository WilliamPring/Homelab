# opentofu/proxmox

**Owns:** the guests themselves on `pve-a` (.10) and `pve-b` (.11): each VM's and LXC's CPU, RAM, disks, NIC and
start-on-boot. Adopted one guest per PR, so this starts empty.
**Doesn't own:** what runs inside a guest (Ansible: k3s nodes; runbooks: Postgres, OpenBao, Valkey, …), the
Proxmox hosts' own setup.

| File | What |
|---|---|
| `guests.tf` | ⭐ One resource per adopted guest. Data-holding guests get `prevent_destroy`. |
| `providers.tf` | One provider per host (`proxmox.pve_a`, `proxmox.pve_b`), TLS verified. |
| `imports.tf` | Adopt a guest: an `import {}` block, then `tofu plan -generate-config-out`. Delete each after its apply. |

Credentials: `TF_VAR_pve_a_api_token`, `TF_VAR_pve_b_api_token` (`tofu-env.fields`), API tokens of `tofu@pve`.
Doc: `docs/platform/opentofu-proxmox.md`.
