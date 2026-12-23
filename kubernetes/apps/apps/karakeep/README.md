# Karakeep

Bookmarks that keep an archived copy of each page (formerly called Hoarder). `https://karakeep.williampring.ca` (Tailscale), LAN `http://<node-LAN-IP>:30300`.

- Manifests: `kubernetes/apps/apps/karakeep/`, namespace `apps`. Not pinned to the 32GB node. On the auto-sync allow-list: merging deploys, so add any new OpenBao key before merging.
- One pod, three containers talking on `127.0.0.1`: karakeep `:3000`, headless chrome `:9222`, meilisearch `:7700`.
  Only `:3000` is in the Service. Never expose 9222 (remote code execution) or 7700.
- Storage: `/data` on NFS `/data/karakeep` (DB + archived pages, precious). `/meili_data` on local-path (search index, rebuildable).
- Secret: OpenBao `homelab/karakeep` → `NEXTAUTH_SECRET`, `MEILI_MASTER_KEY`

## Setup
1. On the file server: `mkdir -p /data/karakeep && chown -R 1000:1000 /data/karakeep`
2. Make the secrets and save them in OpenBao **before** syncing (see platform/openbao.md `## Add or change a secret`):
   ```bash
   openssl rand -base64 36                       # NEXTAUTH_SECRET
   openssl rand -base64 36 | tr -dc 'A-Za-z0-9'  # MEILI_MASTER_KEY
   ```
   Both karakeep and meilisearch read the same `MEILI_MASTER_KEY`. If they disagree, only search breaks.
3. Cloudflare DNS: `karakeep` → master's Tailscale IP, grey cloud.
4. Sync, open the URL and sign up. The first account is admin.
5. Close signups: add `DISABLE_SIGNUPS: "true"` to the karakeep container env and sync.
6. Test: save a URL. In a few seconds it should get a title, screenshot and text.

Apps: browser extension and iOS/Android apps use the hostname plus an API key from Settings.

## AI tagging
Off. To turn it on, add to the karakeep container env:
- OpenAI: `OPENAI_API_KEY` from `karakeep-secret`. Add it to OpenBao **and** to `externalsecret.yaml`, then sync and restart.
- Local Ollama: `OLLAMA_BASE_URL=http://<host>:11434` and `INFERENCE_TEXT_MODEL=<model>`. Slow on CPU (tens of seconds per bookmark).

## Gotchas
- `CreateContainerConfigError`: a key is missing in `homelab/karakeep`, or OpenBao is sealed.
- Saves fail to write: `/data/karakeep` isn't owned by `1000:1000`.
- Title but no screenshot: chrome is the problem. Check `logs -c chrome`; usually memory.
- Chrome `/dev/shm` errors: add an `emptyDir` with `medium: Memory` at `/dev/shm`.
- Search empty: key mismatch or an empty index. Admin → re-index (also after restoring `/data` alone).
- Login loops: use the hostname. `NEXTAUTH_URL` must match.
- Restart after an upgrade: a DB migration ran. Normal.
- Meilisearch is pinned to the version in Karakeep's own compose file, not latest.
