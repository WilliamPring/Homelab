# CI

GitHub Actions checks every push and PR. It reads the repo only and never touches the cluster. Run the same thing locally with `make check`.

## Jobs
- `manifests` (`scripts/ci/validate.sh`): renders every app like Argo does (helm charts included), then kubeconform.
- `conventions` (`scripts/ci/check-conventions.sh`): repo rules the schema can't see:
  - A: app dirs sit exactly at `kubernetes/apps/<ns>/<app>`. One level off and Argo silently ignores it.
  - B: NodePorts unique, 30000–32767
  - C: no `:latest` images
  - D: every `secretKeyRef` matches a key name in that app's `externalsecret.yaml`
  - E: warn on `REPLACE_ME`
  - F: Ingress has TLS + the cluster-issuer annotation
  - G: warn on missing readiness probe or resources
- `lint`: yamllint (pinned)
- `renovate-config`: `renovate.json` parses under `--strict`, using a pinned Renovate
- `render-diff`: not a gate. Posts the rendered before/after diff of every app on the PR, so a one-line chart bump shows what really changes.

## Local
```bash
make check        # everything
make conventions  # fast, no helm
make validate     # needs kubectl, helm, ruby, kubeconform
make lint
make hooks        # pre-commit hooks, once per clone
```

## Gotchas
- CI doesn't block merges. `main` has no branch protection, so red still merges. Treat red as a stop anyway.
- Keep the Renovate job's Node at a version Renovate supports (held at 24 in `renovate.json`). On a newer Node, `npx` silently installs an ancient Renovate and the job goes red.
- kubeconform is checked against a pinned sha256. When Renovate bumps the version, paste the new hash from the release's `CHECKSUMS`.
- A new check must be broken on purpose once to prove it can go red. One glob once matched nothing and passed for weeks.
