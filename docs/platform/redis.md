# Redis / Valkey

One external Valkey at `192.168.68.103:6379` (Proxmox LXC). One ACL user per app.

| App | ACL user | Secret (OpenBao) |
|---|---|---|
| Immich | `redis` (set in `immich/values.yaml`) | `homelab/immich` → `REDIS_PASSWORD` |
| degoog | `degoog` | `homelab/degoog` → `DEGOOG_VALKEY_URL` (full `redis://degoog:…@192.168.68.103:6379`) |

## Add a user for an app
In `redis-cli` on the LXC:
```
ACL SETUSER <app> on resetpass >PASSWORD ~* &* +@all
ACL SETUSER default off
ACL GETUSER <app>
```
- `&*` (pub/sub channels) is required. Without it Immich's microservices die with `NOPERM No permissions to access a channel`.
- If `CONFIG GET aclfile` shows a file, make sure the user is saved there too, or it's lost on restart.
- Put the password in OpenBao, not git.

## Server config
`CONFIG REWRITE` fails (no write access to `/etc/redis.conf`), so edit it as root:
```
bind 0.0.0.0
protected-mode no
```
Then `sudo systemctl restart redis` (check the unit name with `systemctl list-units | grep -i redis`).

## Test from the cluster
```bash
kubectl -n media run redis-test --rm -it --image=valkey/valkey:8 --restart=Never -- \
  valkey-cli -h 192.168.68.103 -p 6379 --user <app> -a '<password>' PING   # → PONG
```
Also try `SET test hello` / `GET test`, and `SUBSCRIBE`/`PUBLISH` from two shells.

## Gotchas
- `write EPIPE` in Immich, or `DENIED … protected mode`: `protected-mode` is still on. Set it to `no` in `/etc/redis.conf`.
- `NOPERM … channel`: the user is missing `&*`. `ACL SETUSER <app> &*`.
- Immich ignores the `REDIS_*` vars if `REDIS_URL` or `REDIS_SOCKET` is set.
- After changing credentials, restart the app so it reconnects.
