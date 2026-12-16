# SOPS/age/KSOPS (retired Nov 2026)

Secrets used to be encrypted in git with SOPS + age and decrypted by KSOPS in Argo. Replaced by
OpenBao + External Secrets: `../platform/openbao.md`. Don't reintroduce `*.enc.yaml` or KSOPS.

Still exists outside git:
- `sops-age` Secret in namespace `argocd` (delete it)
- the age private key on the Arch box

Deep dive on the old design: `secrets-architecture-sops.md` (now a stub; full text in git history).
