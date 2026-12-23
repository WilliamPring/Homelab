# degoog

Search aggregator with plugins, running next to [SearXNG](searxng.md) to compare. `https://search.williampring.ca` · LAN `http://<node-ip>:30882`

- Manifests: `kubernetes/apps/apps/degoog/`, namespace `apps`. Container port 4444 → NodePort 30882. On the auto-sync allow-list: merging deploys, so add any new OpenBao key before merging.
- Cache: the external Valkey `192.168.68.103`, as its own ACL user `degoog`
- State: 2Gi local-path PVC `degoog-data` → `/app/data`. The `fix-perms` initContainer chowns it to 1000.
- Secret: OpenBao `homelab/degoog` → `DEGOOG_SETTINGS_PASSWORDS` (the settings UI password), `DEGOOG_VALKEY_URL`

## Setup
1. On the Valkey LXC, with a random password: `ACL SETUSER degoog on >NEWPASS ~* &* +@all`, then save ([redis.md](../platform/redis.md)).
2. In OpenBao `homelab/degoog`, set both keys. The URL is `redis://degoog:NEWPASS@192.168.68.103:6379`.
3. Sync in Argo and run a search.

Changing a key: `bao kv patch homelab/degoog KEY=…`, then force-sync and restart:
```bash
sudo k3s kubectl -n apps annotate externalsecret degoog-secret force-sync=$(date +%s) --overwrite
sudo k3s kubectl -n apps rollout restart deploy/degoog
```

## Gotchas
- `CreateContainerConfigError … couldn't find key`: a key is missing in OpenBao, so the whole Secret stops updating.
- 502/503 on the domain: the Ingress backend port must be 4444.
- Can't reach Valkey: the LXC is down, or the `degoog` password no longer matches the one in `DEGOOG_VALKEY_URL`.
- To do: the old shared `redis` Valkey user's password was once in git and only Immich still uses it. Rotate it, and update `REDIS_PASSWORD` in `homelab/immich`.
