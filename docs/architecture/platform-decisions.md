# Platform decisions

One line each: what we picked, and why.

## Still current
- k3s, not kubeadm, because it's one small binary and full Kubernetes is too heavy for this hardware.
- Tailscale for cluster networking and remote access, because it handles NAT and keys for us. A host-level Mullvad VPN would route everything (SSH, k3s) through Mullvad and cut you off when it drops.
- Mullvad only through a Gluetun sidecar on the pods that need it, because it leaves host networking and every other pod alone. One tunnel per VPN pod is fine at this size.
- cert-manager, not Traefik's built-in ACME, because certs become cluster-wide Secrets instead of an `acme.json` on one node's disk, and it renews by itself. Costs about 300MB RAM.
- Flat hostnames, `<app>.williampring.ca`. The older `<app>.<function>.` scheme was dropped.
- Tailscale-only by default: DNS points at the master's Tailscale IP, no router port forwards. Internet-facing on purpose: `public-immich.`, plus `deploy.` (Argo) and `bark.` through a Cloudflare tunnel → NPMplus. `deploy.` also sits behind Cloudflare Access.
- Cloudflare config as code with OpenTofu (open-source Terraform), not Terraform or the dashboard: same language, MPL licence, built-in state encryption. State in R2, encrypted; applied by hand like the manual-sync apps. Starts small (Access + wildcard DNS); the tunnel routes come only after importing them exactly.

## Planned, not in the repo
- Traefik as a DaemonSet with hostPort 80/443, so ingress isn't tied to one node. k3s's `svclb` doesn't catch traffic arriving on `tailscale0`; hostPort does (check with `sudo ss -tlnp | grep -E "80|443"`).
- Nothing in git configures Traefik today, so the cluster runs k3s's default. If there's a hand-placed `/var/lib/rancher/k3s/server/manifests/traefik-config.yaml` on the master, it's out-of-git state: capture it.
