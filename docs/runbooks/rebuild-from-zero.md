# Rebuild from zero

`k` = `sudo k3s kubectl`, run on the master.

1. Hosts: Proxmox (`proxmox-install.md`), VMs master `.63` and worker `.62`. Restore the LXCs that hold data first: NFS `.50`, Postgres `.7`, Valkey `.103`, OpenBao `.91`, Immich's Postgres `.10` (`immich-db-lxc.md` → Disaster recovery).
2. Nodes: `cd ansible && cp vars/secrets.example.yaml vars/secrets.local.yaml` (fill `immich_db_password`), then `ansible-playbook site.yml -K`. It stops for `tailscale up` on each node; re-run after.
3. Argo: `k create namespace argocd && k apply -k kubernetes/bootstrap/argocd/ -n argocd`.
4. ESO's OpenBao login, by hand:
   ```bash
   k create namespace external-secrets
   k -n external-secrets create secret generic openbao-approle --from-literal=role-id=<id> --from-literal=secret-id=<id>
   ```
5. Register apps: `k apply -f kubernetes/bootstrap/apps.yaml` (all show OutOfSync).
6. Sync in order, waiting for Healthy: `cert-manager` → `cloudflare-api-token` Secret by hand (`platform/tls.md`) → `cert-manager-issuer` → `bark` → `gatus`.
7. Sync the rest. Immich order: `immich-prereqs` → `immich` → `immich-public-proxy`. Then each app's doc for first-run steps.
8. Phone: Bark device key, Paperback/Aidoku, Kindle (see the app docs).

Cloudflare is outside the cluster, so a rebuild doesn't touch it: the wildcard `*` record and the Access apps are in `opentofu/cloudflare/` (if the master's Tailscale IP changed, update `master_tailscale_ip` and `make tofu-apply`; `docs/platform/opentofu.md`). If OpenBao itself was lost: recreate `operator/opentofu` (`docs/platform/openbao.md`). Make new Cloudflare and R2 tokens if the old ones are gone, but the state passphrase must be the one in the password manager, or the encrypted state in R2 can't be read. Your `terraform.tfvars` is gitignored: copy it back from the password manager. Not in git, recreate by hand: other Cloudflare DNS records (per-app A → master Tailscale IP, grey cloud), NFS folders owned 1000:1000, Valkey ACL users, the OpenBao unseal key (password manager).

Done when `k get applications -n argocd` is all Synced/Healthy, `k get certificate -A` all READY, and `https://status.williampring.ca` is green.
