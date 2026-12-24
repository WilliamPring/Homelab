# opentofu/proxmox

**Owns:** the guests themselves on `pve-a` (.10) and `pve-b` (.11): each VM's and LXC's CPU, RAM, disks, NIC and
start-on-boot. Resizing the worker, or rebuilding an LXC, becomes a PR + a plan you read.

**Doesn't own:** what runs inside a guest (Ansible: k3s nodes; runbooks: Postgres, OpenBao, Valkey, CouchDB), the
Proxmox hosts' own setup.

## Status

**Nothing adopted yet.** `guests.tf` is empty and `imports.tf` only holds a commented example. Until a guest's
resource is in `guests.tf`, the Proxmox UI is still where it's changed. Update this line as guests come in.

## Files

| File | What |
|---|---|
| `guests.tf` | ⭐ One resource per adopted guest. Data-holding guests get `prevent_destroy`. |
| `imports.tf` | Adoption, one guest per PR. Each block is deleted after the apply that imported it. |
| `providers.tf` | One provider per host (`proxmox.pve_a`, `proxmox.pve_b`), API tokens from the environment, TLS verified. |
| `versions.tf`, `variables.tf` | Pins (`bpg/proxmox`), R2 state `proxmox/terraform.tfstate`, encryption, inputs. |

Credentials: `TF_VAR_pve_a_api_token`, `TF_VAR_pve_b_api_token` (`tofu-env.fields`), API tokens of `tofu@pve`.

## One-time setup

### 1. An API token on each host (not root's password)
On **each** host's shell (pve-a, then pve-b):
```bash
pveum user add tofu@pve --comment "OpenTofu (opentofu/proxmox)"
pveum acl modify / --users tofu@pve --roles PVEVMAdmin,PVEDatastoreUser,PVEAuditor
pveum acl modify /sdn/zones/localnetwork --users tofu@pve --roles PVESDNUser   # use vmbr0 (PVE 8+)
pveum user token add tofu@pve tofu --privsep 0    # prints the secret ONCE
```
The token is `tofu@pve!tofu=<the uuid it printed>`. `--privsep 0`: the token has the user's rights, no more.
A plan that fails with *permission denied* names the missing privilege: add it to the user, not root.

### 2. Trust each host's certificate
Proxmox signs its web cert with its own CA. Verify it instead of `insecure = true`. On the Arch box:
```bash
for h in 10 11; do
  scp root@192.168.68.$h:/etc/pve/pve-root-ca.pem /tmp/pve-$h-root-ca.pem
  sudo trust anchor --store /tmp/pve-$h-root-ca.pem
done
curl -sI https://192.168.68.10:8006 | head -1     # no certificate error = trusted
```
(macOS: `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain <file>`.)
If the two hosts are a Proxmox cluster they share one CA; adding it twice is harmless.

### 3. Store the tokens in OpenBao, not in a file
OpenBao UI → `operator/` → `opentofu` → **Create new version**, add two rows (keep the existing ones):
`TF_VAR_pve_a_api_token`, `TF_VAR_pve_b_api_token`. Or `bao kv patch operator/opentofu TF_VAR_pve_a_api_token=…`
(then clear that shell history line).

### 4. tfvars
```bash
cp opentofu/proxmox/terraform.tfvars.example opentofu/proxmox/terraform.tfvars   # account_id, same as cloudflare's
```

## Adopt a guest (one per PR)
Start with one you can lose: the exit-node LXC (.100) or CouchDB (.8). Postgres, OpenBao, Valkey, NFS and the k3s VMs
come last, each with `prevent_destroy`.

1. Find its node name and id on the host: `pct list` (LXCs) / `qm list` (VMs). The node name is the host's
   Proxmox name (`pvesh get /nodes`), probably `pve-a` / `pve-b`.
2. Uncomment/copy the example in `imports.tf`: `provider` (which host), `to` (`proxmox_virtual_environment_container.<name>`
   for an LXC, `proxmox_virtual_environment_vm.<name>` for a VM), `id = "<node>/<vmid>"`.
3. Generate its config:
   ```bash
   source scripts/tofu-env.sh proxmox
   cd opentofu/proxmox && tofu init -input=false && tofu plan -generate-config-out=generated.tf
   ```
4. Move the block from `generated.tf` into `guests.tf` and clean it up: add `provider = proxmox.pve_x`, drop empty
   blocks and attributes the plan calls read-only, add `lifecycle { prevent_destroy = true }` if it holds data.
   Delete `generated.tf`.
5. `make tofu-plan MOD=proxmox` until it says **`1 to import, 0 to add, 0 to change, 0 to destroy`**.
   - *must be replaced* because of `operating_system`, `template_file_id`, `clone` or `initialization`: those
     only matter when a guest is created. Add them to `lifecycle { ignore_changes = [...] }`; never apply a replace.
   - Small *update in-place* that only restates what's live (a description, a default): fine.
6. PR, merge, `make tofu-apply MOD=proxmox` from `main`, plan again → *No changes*. Delete its `import` block in the
   next PR, and update **Status** above.

## Day to day (once guests are adopted)
```bash
source scripts/tofu-env.sh proxmox
make tofu-plan  MOD=proxmox
make tofu-apply MOD=proxmox    # only after reading the plan
```
- Resize (e.g. the worker's RAM): change `memory.dedicated` / `cpu`, PR, plan. RAM/CPU changes on a VM need a reboot,
  and the VM resource can do it on apply (`reboot_after_update`). Set that explicitly on each k3s VM (`false` = you
  drain and `qm reboot <vmid>` when you choose) rather than relying on the provider default.
- Drift: a change made in the Proxmox UI shows up in the plan. Put it in code, or let apply undo it.
- New guest: write its resource directly (template, cloud-init IP), plan, apply, then Ansible/runbook for the inside.

## Gotchas
- `x509: certificate signed by unknown authority`: step 2 not done on this machine.
- `401 authentication failure`: the token value in OpenBao is incomplete; it must be the whole `tofu@pve!tofu=<uuid>`.
- Plan wants to destroy a data guest: `prevent_destroy` stops it. Read why (usually a creation-only attribute, see
  step 5) and fix the `.tf`, never remove the guard to "get past it".
- Disks: shrinking isn't possible in Proxmox. A smaller `size` in the `.tf` means a replace: don't.
