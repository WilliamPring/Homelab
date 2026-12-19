# Actual Budget (removed Dec 2026)

Envelope budgeting. Was `actual.williampring.ca`, NodePort 30506, namespace `apps`. One container, SQLite, no secret.

Left behind:
- The budget files on NFS `192.168.68.50:/data/actual`, served by the Retain PV `actual-data-nfs`. That folder is the whole financial history. Export it from the app first if you want it in another tool.
- Live cluster objects (Deployment, Service, Ingress, PVC, PV, `actual-tls`) and the Cloudflare `actual` record. See `../runbooks/cluster-cleanup.md`.

It was never moved to TrueNAS. To bring it back, restore `kubernetes/apps/apps/actual/` and `docs/apps/actual.md` from git history (the commit before "remove actual and karakeep").
