# qBittorrent + Gluetun

Torrent client through Mullvad VPN. Gluetun + qBittorrent share one pod.

**URLs:** `https://qbittorrent.williampring.ca` · LAN `http://192.168.68.62:30080`

**Storage:** Downloads NFS `tank/media` at `/data` · Config local-path PVC

**Runs as:** `arr` (2103:3001)

**Secrets:** OpenBao `homelab/qbittorrent` → `WIREGUARD_PRIVATE_KEY`, `WIREGUARD_ADDRESSES` (IPv4 only)

## VPN locks
1. Start order: qBittorrent waits for tunnel
2. Kill switch: firewall drops non-tun traffic
3. Interface binding: `Session\Interface=tun0`
4. DNS: Gluetun DNS-over-TLS (`dnsPolicy: None`)

## Setup
```bash
# TrueNAS
mkdir -p /mnt/tank/media/torrents/{incomplete,tv,movies}
chown -R 2103:3001 /mnt/tank/media/torrents && chmod -R 775 /mnt/tank/media/torrents
```
1. Mullvad: WireGuard config → download `.conf`, extract PrivateKey + IPv4 address
2. Add both to OpenBao `homelab/qbittorrent`
3. Sync in Argo, wait for `2/2` containers
4. Temp password: `kubectl logs -n media deploy/qbittorrent -c qbittorrent | grep password`

## Verify no leaks
```bash
Q="kubectl exec -n media deploy/qbittorrent -c qbittorrent --"
$Q curl -s https://am.i.mullvad.net/connected   # must say connected
$Q cat /etc/resolv.conf                          # must be 127.0.0.1
```

## Rotate key
Revoke on mullvad.net → `bao kv patch homelab/qbittorrent ...` → sync → `rollout restart deploy/qbittorrent -n media`