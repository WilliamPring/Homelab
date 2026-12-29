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
- `opentofu`: `tofu fmt -check` + `tofu validate` on every module in `opentofu/` (each folder with a `versions.tf`) with the pinned OpenTofu and provider. No credentials: it never plans or applies (you do, by hand: `docs/platform/opentofu.md`). **Not a required check yet**: add `opentofu (fmt · validate)` in Settings → Branches if you want it to block merges.
- `render-diff`: not a gate. Posts the rendered before/after diff of every app on the PR, so a one-line chart bump shows what really changes.

## Local
```bash
make check        # everything
make conventions  # fast, no helm
make validate     # needs kubectl, helm, ruby, kubeconform
make lint
make tofu-check   # opentofu/: fmt + validate every module (needs tofu)
make hooks        # pre-commit hooks, once per clone
```

## Gotchas
- CI blocks PR merges. `main`'s branch protection requires the four `validate` jobs (`manifests …`, `conventions …`,
  `yamllint`, `renovate.json is valid`) — this is what makes Renovate's automerge safe. Admins can still push straight
  to `main` (no `enforce_admins`), so a direct push is NOT gated: CI runs after it and only reports.
- Renamed a job in `validate.yaml`? Update the required checks (repo Settings → Branches) in the same change, or every
  PR waits forever for a check name that never reports.
- "Allow auto-merge" is on, so Renovate uses GitHub's native auto-merge: GitHub merges the moment the required checks
  pass. Never remove the required checks while it is on — GitHub would then merge instantly, red or not.
- OpenTofu is pinned exactly in `validate.yaml` (`OPENTOFU_VERSION` + sha256). `required_version` in `opentofu/cloudflare/versions.tf` is a range (`~> 1.13.0`) so a package-manager `tofu` works locally; a Renovate bump past 1.13.x needs that range raised too. Paste the new hash like Helm's.
- Helm is pinned in `validate.yaml` (`HELM_VERSION` + sha256), not taken from the runner image, which changes under you.
  Keep it equal to the Helm that Argo bundles, so CI renders what Argo renders (Argo v3.6.7 → Helm 4.3.3). An Argo
  bump that moves its Helm means the same bump here.
- The Renovate job runs the validator with `--strict`: a config that only needs MIGRATING fails it. When a Renovate bump
  turns this job red, run the same version locally and apply its `newConfig`.
- Keep the Renovate job's Node at a version Renovate supports (held at 24 in `renovate.json`). On a newer Node, `npx` silently installs an ancient Renovate and the job goes red.
- kubeconform is checked against a pinned sha256. When Renovate bumps the version, paste the new hash from the release's `CHECKSUMS`.
- A new check must be broken on purpose once to prove it can go red. One glob once matched nothing and passed for weeks.
