# opentofu/

Things **outside** the cluster that have an API, described as code. Each folder is one module: its own state,
its own credentials, its own `README.md` saying what it owns. Nothing lives directly in this folder.

```bash
source scripts/tofu-env.sh <module>   # from the repo root: loads that module's credentials from OpenBao
make tofu-plan  MOD=<module>          # read it: + create, ~ update, - destroy, -/+ replace (careful)
make tofu-apply MOD=<module>          # from main, after merging; applies exactly the plan you read
```
`MOD` defaults to `cloudflare`. Never from CI (CI only runs `fmt` + `validate`).

Every module has the same shape:

| File | What |
|---|---|
| `README.md` | What it owns and what it doesn't. Start here. |
| `main.tf` or topic files | The resources. The part you edit. |
| `variables.tf` | Inputs, filled from `terraform.tfvars` (gitignored) or `TF_VAR_*` (secrets, via tofu-env). |
| `outputs.tf` | Values printed after apply (`tofu output`). Only if the module has any. |
| `providers.tf` | How it connects (address, where credentials come from). |
| `versions.tf` | Pins + state in R2 + state encryption. Boilerplate. |
| `imports.tf`, `moved.tf` | One-time adopt / rename. Deleted after the apply that uses them. |
| `terraform.tfvars.example` | Copy to `terraform.tfvars` and fill. |
| `tofu-env.fields` | Which `operator/opentofu` fields `tofu-env.sh` loads for it (only if it needs any). |
| `.terraform.lock.hcl` | Provider checksums. Generated, committed. |

Full guide: `docs/platform/opentofu.md`.
