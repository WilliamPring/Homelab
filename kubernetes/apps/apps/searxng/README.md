# SearXNG

Private metasearch. No state; settings in ConfigMap.

**URLs:** `https://private.williampring.ca` · LAN `http://<node>:30880`

**Browser search engine:** `https://private.williampring.ca/search?q=%s`

**Auto-sync:** Yes

## After config change
```bash
kubectl -n apps rollout restart deploy/searxng
```