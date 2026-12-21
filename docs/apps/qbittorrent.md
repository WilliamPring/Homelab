# qBittorrent + Gluetun

Torrent client whose traffic only leaves through Mullvad. Gluetun (the VPN container) and qBittorrent share one pod, so they share one network.

- WebUI: `https://qbittorrent.williampring.ca` (Tailscale) or `http://192.168.68.62:30080` (LAN, plain HTTP)
- Manifests: `kubernetes/apps/media/qbittorrent/`, namespace `media`, on the 32GB worker
- Downloads: NFS TrueNAS `tank/media` mounted at `/data`; torrents go to `/data/torrents/<category>`. The same mount as Sonarr/Radarr, so imports are hardlinks (`arr-stack.md`). Config: local-path PVC.
- Runs as `arr` (PUID 2103, PGID 3001), UMASK 002. Who owns what on TrueNAS: `docs/platform/nas.md`.
- Secret: OpenBao `homelab/qbittorrent` → `WIREGUARD_PRIVATE_KEY`, `WIREGUARD_ADDRESSES`
- Exit: `SERVER_COUNTRIES=Canada`, `SERVER_CITIES=Toronto` in `deployment.yaml`

## The four locks
Locks 1–3 each stop leaks on their own. Lock 4 covers DNS, which they don't.
1. Start order: Gluetun is a native sidecar, so qBittorrent doesn't start until the tunnel is healthy.
2. Kill switch: Gluetun's firewall drops anything not going through the tunnel.
3. Interface binding: `Session\Interface=tun0` in `configmap.yaml`.
4. DNS: `dnsPolicy: None` + `nameservers: [127.0.0.1]` sends lookups to Gluetun's DNS-over-TLS, not CoreDNS. Without it, your ISP sees every tracker you look up, and an IP check still passes.

If the tunnel is down for about 90s the pod goes NotReady and Gatus alerts.

## Setup
1. Mullvad account → WireGuard configuration → Linux → Generate key → download any `.conf`.
   Copy `PrivateKey` and the **IPv4 part only** of `Address` (IPv6 breaks Gluetun). Uses one of your 5 device slots.
2. Save both keys in OpenBao **before** syncing: engine `homelab/`, entry `qbittorrent`.
   ```bash
   bao kv put homelab/qbittorrent WIREGUARD_PRIVATE_KEY='<PrivateKey>' WIREGUARD_ADDRESSES='10.x.x.x/32'
   ```
   The address is the IPv4 part of `Address` with its `/32`, never `/24`, never the IPv6 part. It belongs to that key:
   a new key means a new address. `put` replaces the whole entry; to change one key later use `bao kv patch`
   (or "Create new version" with BOTH rows filled), or the other key silently disappears.
3. On TrueNAS, as root:
   ```bash
   mkdir -p /mnt/tank/media/torrents/{incomplete,tv,movies}
   chown -R 2103:3001 /mnt/tank/media/torrents && chmod -R 775 /mnt/tank/media/torrents
   ```
4. Cloudflare DNS: `qbittorrent` → master's Tailscale IP, grey cloud.
5. Sync in Argo. `Init:1/2` for a bit is Gluetun connecting; wait for `2/2`.
6. Temp admin password: `sudo k3s kubectl logs -n media deploy/qbittorrent -c qbittorrent | grep -i password`.
   Log in as `admin`, then set a real one in Tools → Options → WebUI (until then the password changes on every restart).
   Forgot it: delete the `WebUI\Password_PBKDF2` line from `/config/qBittorrent/qBittorrent.conf` and restart.
7. Options → BitTorrent → seeding limits (e.g. ratio 2 or 14 days, then remove). A hardlinked file only frees disk
   space once BOTH the torrent and the library copy are gone.

The config in `configmap.yaml` is only copied on first start. To reset it, delete `/config/qBittorrent/qBittorrent.conf` and restart.

## Check it's not leaking
After setup and after any pod change (update, new key, moved node), on the master:
```bash
bash scripts/check-vpn.sh               # Mullvad connected · pod IP ≠ home IP · DNS = 127.0.0.1 · DNS resolves
bash scripts/check-vpn.sh --killswitch  # + drops tun0 and proves the pod has NO internet, then waits for it back
```
It exits non-zero on any FAIL and tells you to scale qBittorrent to 0 until it's fixed.

Once, to see what **peers** see (the script can't): ipleak.net → Torrent Address detection → Activate → add its magnet link in qBittorrent. The IP it lists must be a Mullvad IP, never your home IP. Delete the test torrent after.

## Day to day
- Change location: edit `SERVER_CITIES` and sync.
- Rotate the key: revoke on mullvad.net, `bao kv patch homelab/qbittorrent ...`, sync, then `rollout restart deploy/qbittorrent -n media`.
- Image tag is the long `5.3.0_v2.1.2-ls485` form because LinuxServer re-pushes short tags. Renovate has a regex rule for it in `renovate.json`; change both together.

## Move to TrueNAS (one-time, Dec 2026)
qBittorrent moved from `192.168.68.50:/data/downloads` to TrueNAS `tank/media`, so the *arrs can hardlink. The PV/PVC got new names (`qbittorrent-media*`) because a PV's NFS server/path can't be changed in place.
1. TrueNAS folders, as root:
   ```bash
   mkdir -p /mnt/tank/media/torrents/{incomplete,tv,movies}
   chown -R 2103:3001 /mnt/tank/media/torrents && chmod -R 775 /mnt/tank/media/torrents
   ```
2. Stop it: `sudo k3s kubectl -n media scale deploy/qbittorrent --replicas=0`.
3. Copy, on TrueNAS as root:
   ```bash
   rsync -aH --numeric-ids root@192.168.68.50:/data/downloads/complete/   /mnt/tank/media/torrents/complete/
   rsync -aH --numeric-ids root@192.168.68.50:/data/downloads/incomplete/ /mnt/tank/media/torrents/incomplete/
   chown -R 2103:3001 /mnt/tank/media/torrents && chmod -R u+rwX,g+rwX /mnt/tank/media/torrents
   ```
4. Merge, then Sync qbittorrent **with Prune**: Argo creates the new PV/PVC, removes the old claim and scales back to 1. The config PVC is kept; LinuxServer's init re-owns it to 2103.
5. The live `qBittorrent.conf` still says `/downloads` (the ConfigMap only seeds a first start). In the WebUI → Options → Downloads: Default Torrent Management Mode **Automatic**, default save path `/data/torrents`, incomplete `/data/torrents/incomplete`.
6. Existing torrents: select all → Set location → `/data/torrents/complete`. Any that show Missing Files: right-click → Force recheck.
7. Clean up once seeding works: `sudo k3s kubectl delete pv qbittorrent-downloads-nfs` (Retain, so the PV outlives its claim), then `/data/downloads` on .50.

## Gotchas
- Stuck at `Init:1/2`: bad or revoked key, or an IPv6 address. Check `logs -c gluetun`.
- Gluetun CrashLoopBackOff with `WIREGUARD_ADDRESSES` unset/empty: the current OpenBao version lost the key (a `put`
  with only one key). `bao kv get -version=N homelab/qbittorrent` to find the good one, then `bao kv rollback -version=N`
  or `bao kv patch`, force-sync the ExternalSecret, restart.
- Stuck after a reboot with `file exists` in the logs: a stale ip rule. The `postStart` hook usually clears it; else delete the pod.
- `tun` mount error: the node needs `/dev/net/tun` (`sudo modprobe tun`).
- WebUI says `Unauthorized`: needs `WebUI\HostHeaderValidation=false` in the config on the PVC.
- WebUI times out but the pod is Ready: `FIREWALL_INPUT_PORTS` must include `8080`.
- One tracker never resolves: Gluetun's malware blocklist. Add `DNS_UNBLOCK_HOSTNAMES=<host>`.
- DNS drops for a minute daily: the blocklist refresh. `DNS_UPDATE_PERIOD=0` turns it off.
- It can't resolve `*.svc.cluster.local`. That's lock 4. Let other apps call it, not the reverse (Sonarr/Radarr call it). Never add CoreDNS back.
- Imports are copies, not hardlinks: qBittorrent and the *arrs must see the same `/data` mount of `tank/media`.
- No port forwarding on Mullvad, so you're "not connectable". Downloads still work.
