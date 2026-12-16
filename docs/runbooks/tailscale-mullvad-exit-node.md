# Tailscale exit node through Mullvad (LXC)

Not finished. Goal: iPhone picks `exit-node` in Tailscale and browses out through Mullvad.

- LXC `exit-node`: `eth0` 192.168.68.100, `tailscale0` 100.100.232.125, `mullvad` 10.66.174.179
- iPhone Tailscale IP: 100.78.220.105
- The WireGuard interface is `mullvad` (from `/etc/wireguard/mullvad.conf`), not `wg0`.

## Setup
1. `apt install resolvconf` (wg-quick fails without it), then `wg-quick up mullvad`. Check: `ping -I mullvad 8.8.8.8`.
2. Install Tailscale and advertise as an exit node. `tailscale status` should say "offers exit node".
3. Forwarding:
   ```bash
   echo "net.ipv4.ip_forward=1" >> /etc/sysctl.d/99-tailscale-mullvad.conf
   sysctl -p /etc/sysctl.d/99-tailscale-mullvad.conf
   ```
4. Check routing. You need `iif`, or the test is meaningless:
   ```bash
   ip route get 8.8.8.8 from 100.78.220.105 iif tailscale0
   # want: dev mullvad table 51820
   ```

## Status
Working: Mullvad tunnel, Tailscale, exit node advertised, forwarding, routing.
Left to verify: NAT/firewall for return traffic (`nft list ruleset`), then the iPhone test: pick the exit node, check the public IP is Mullvad's, and watch `watch -n 1 'wg show mullvad'` counters go up.

## Gotchas
- Mullvad already does policy routing (fwmark `0xca6c`, table `51820`). Don't add your own table or default routes, and don't remove those rules.
- I made a table `200 mullvad` while debugging. It isn't needed. Remove it:
  ```bash
  sed -i '/^[[:space:]]*200[[:space:]]\+mullvad[[:space:]]*$/d' /etc/iproute2/rt_tables
  ip route del default dev mullvad table 200 2>/dev/null || true
  ```
- Save `nft list ruleset` before touching the firewall.
- `tailscale0` existing means TUN works in the LXC.

## Health check
`ip a` (eth0, mullvad, tailscale0) → `tailscale status` → `wg show mullvad` (recent handshake) → `sysctl net.ipv4.ip_forward` = 1 → `ip route show table 51820` = `default dev mullvad` → the `ip route get` above. If all good, the problem is NAT/firewall.
