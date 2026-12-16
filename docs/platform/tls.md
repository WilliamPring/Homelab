# TLS (cert-manager)

Every `*.williampring.ca` host gets a Let's Encrypt cert through cert-manager, validated by a Cloudflare DNS-01 TXT record. That works even though the hosts are Tailscale-only.

- Argo apps: `cert-manager` (Helm chart, sync first), then `cert-manager-issuer` (ClusterIssuer `letsencrypt`)
- Hand-made, not in git: `cloudflare-api-token` Secret in `cert-manager` (Cloudflare "Edit zone DNS" token)

## Day-to-day
- New host: add `cert-manager.io/cluster-issuer: letsencrypt` + a `tls:` block to the Ingress, and a grey-cloud DNS record → master's Tailscale IP. Cert shows up in 1–2 min.
- Renewal is automatic.
- Upgrades: one minor at a time. Read https://cert-manager.io/docs/releases/upgrading/, merge, sync, check certs.
- Rotate the Cloudflare token:
  ```bash
  sudo k3s kubectl -n cert-manager create secret generic cloudflare-api-token \
    --from-literal=api-token='<NEW>' --dry-run=client -o yaml | sudo k3s kubectl apply -f -
  ```

## Gotchas
- Sync fails with `annotations: Too long`: the app needs `ServerSideApply=true`.
- Cert stuck, challenge "propagation": uncomment `dns01RecursiveNameservers*` in `values.yaml`.
- Challenge `401` / `error listing zones`: bad Cloudflare token. Rotate it.
- Issuer: "no matches for kind ClusterIssuer": sync `cert-manager` first.
- Debug: `sudo k3s kubectl get certificate,order,challenge -A`.
