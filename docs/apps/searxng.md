# SearXNG

Private metasearch. `https://private.williampring.ca` · LAN `http://<node-ip>:30880`

- Manifests: `kubernetes/apps/apps/searxng/`, namespace `apps`. On the auto-sync allow-list.
- Image pinned by digest (upstream tags aren't semver). No state; settings come from `configmap.yaml`.
- Browser search engine: `https://private.williampring.ca/search?q=%s` (needs Tailscale)

## Gotchas
- After a ConfigMap change, restart it: `sudo k3s kubectl -n apps rollout restart deploy/searxng`
- Readiness probe failing: usually a YAML error in `settings.yml`. Check the logs.
- Engines showing CAPTCHAs: IP rate limits. Disable the worst ones in Preferences → Engines.
- Known debt: `server.secret_key` is still the template placeholder. Fix it with an OpenBao secret passed as `SEARXNG_SECRET`.
