# This homelab vs production

How a production cluster would differ, and what's worth learning next. Some simplifications here are the right call at home, not mistakes.

| Area | Here | Production |
|---|---|---|
| App delivery | Argo CD + ApplicationSet, manual sync (an allow-list auto-syncs) | GitOps, usually auto-sync |
| Nodes | Hand-installed Debian + Ansible | cloud-init, or an immutable OS like Talos |
| Control plane | One master | 3+ for HA |
| Secrets | OpenBao + External Secrets | Same idea (Vault/ESO), or SOPS / Sealed Secrets |
| Ingress/TLS/DNS | Traefik + cert-manager; DNS records by hand | Plus ExternalDNS |
| Observability | kube-prometheus-stack, Loki/Alloy, Grafana, Alertmanager → Bark, Gatus | Same stack |
| Storage | NFS (precious) + local-path (rebuildable), backups not automated | Longhorn/Ceph + Velero |
| Policy | Pinned images and probes checked in CI | RBAC, NetworkPolicies, Pod Security, Kyverno, Trivy |
| CI | Render + kubeconform + conventions + yamllint + render diff, not required to merge | Required pipeline with scans |
| Environments | One cluster | dev / staging / prod |

## Fine to keep simple
One master, NFS + local-path, one cluster with no staging, Tailscale instead of a load balancer.

## Next to learn, in order
1. Backups you've actually restored from: restic or Backrest to off-site, then one practice restore. Biggest gap.
2. Pin k3s and upgrade it through git (system-upgrade-controller).
3. Pod Security in warn mode: label a namespace `pod-security.kubernetes.io/warn: restricted` to see what would fail without blocking.
4. ExternalDNS, so adding an app needs no manual DNS step.
5. ansible-lint and trivy in CI, and make CI a required check.
6. Later, maybe: HA control plane, Longhorn, Velero, Kyverno, Talos.
