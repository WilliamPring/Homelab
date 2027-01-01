# CRS310 basement switch — management bring-up (Phase A)

Status as of 2027-01-01: **Phase A steps 1–4 done** (first access, DHCP audit, mgmt IP/route/DNS, hardening + NTP).
Remaining: bench test (step 5), basement move (step 6), cleanup after ~48 h stable. Phase B (VLANs) deferred.

| | |
|---|---|
| Device | MikroTik CRS310-8G+2S+IN, RouterOS 7.21.5 (channel: **stable** — 7.25.3 available, update pending) |
| Identity | `crs310-homelab` |
| MAC (mgmt) | `38:32:7A:51:75:06` — verified: it answers ARP for 192.168.68.4 with this MAC |
| Link-local | `fe80::3a32:7aff:fe51:7506` (used for probes before any IP config existed) |
| Mgmt IP | `192.168.68.4/22` on `bridge` — outside the DHCP pool, never leased |
| Fallback IP | `192.168.88.1/24` on `bridge` (factory defconf) — removed at cleanup |
| Access | WebFig / SSH / Winbox on 68.4 · DNS 192.168.68.1 · default route via 68.1 · NTP pool.ntp.org |

## Network facts (verified 2027-01-01)

| Fact | Value |
|---|---|
| Router | TP-Link (OUI 5C:62:8B), `192.168.68.1` |
| LAN | `192.168.68.0/22` = 192.168.68.0 – 192.168.71.255 |
| DHCP pool | `192.168.68.50 – 192.168.71.250` (revealed by a TP-Link reservation-UI error; .4 is below it → no reservation needed) |
| PC | `enp5s0`, `192.168.68.74/22` DHCP; temp `192.168.88.2/24` added for factory access (removed at cleanup) |
| Known hosts | .1 router · .5/.7/.9 VMs/LXCs · .50 NFS · .62/.63 k3s nodes · .71 · .79 · .89 · .91 OpenBao · .96 · .103 Valkey · .104 · .106 |
| Verified silent (free) | .2 .3 .4 .6 .8 .10 .12 .14 .16 .18 |

## What was done (2027-01-01)

### Step 1 — first access
Factory WebFig (`admin` / blank password → forced to set a new one). Identity set to `crs310-homelab`.
Temp IP `192.168.88.2/24` on the PC to reach the factory `192.168.88.1`.

### Step 2 — DHCP audit (no-op, by design)
`/ip dhcp-server print` → **empty**. This unit's factory config never had a DHCP server, so the
"rogue DHCP leaking 88.x leases" concern (based on the standard defconf) does not apply here. Nothing to disable.

### Step 3 — mgmt IP, route, DNS
```routeros
/ip address add address=192.168.68.4/22 interface=bridge
/ip route add dst-address=0.0.0.0/0 gateway=192.168.68.1
/ip dns set servers=192.168.68.1
```
- `/22` because the LAN is 68.0–71.255. With `/24` the switch would treat 69–71.x as off-link.
- Route + DNS serve the switch's **own management plane only** (NTP, update checks, name resolution).
  LAN traffic is bridged at wire speed and is IP-agnostic — the switch routes nothing for other devices.
- `add` (not replace): factory `192.168.88.1/24` coexists as a fallback until cleanup.

Verified from the PC: ping 2/2 ~0.2 ms · ARP for 68.4 → `38:32:7a:51:75:06` (the switch's MAC) ·
HTTP 200 with `<title>RouterOS</title>`.

**Artifact:** the route command ran twice → two identical `As+ 0.0.0.0/0 via 192.168.68.1` entries (ECMP
pair). Harmless while identical, a trap if one is ever edited. Fix: `/ip route remove 0` — confirm done
(open item below).

### Step 4 — hardening + NTP
```routeros
/ip service set telnet disabled=yes
/ip service set ftp disabled=yes
/system ntp client set enabled=yes servers=pool.ntp.org
```
Services after: `ftp X` · `ssh ✓` · `telnet X` · `www ✓` · `www-ssl X` · `discover ✓` (MNDP — **keep**:
it's how Winbox finds the switch by MAC at L2, part of the recovery parachute) · `winbox ✓` · `api ✓` ·
`api-ssl ✓` (optional disable, open item). DNS stays `allow-remote-requests: no` — the switch is not an
open resolver for the LAN.

NTP motivation: log line `cloud change time Jul/02/2026 => Jan/01/2027` — the clock was ~6 months off.
After enabling, `status: waiting`; clock then verified accurate from the PC (HTTP Date header matched the
PC to the second at 2027-01-01 20:37:50 GMT). Confirm `status` left `waiting` (open item).

The `login failure for user admin from 192.168.88.2 via web` log line was the owner's own first WebFig
attempt (blank-password dance) — benign, RouterOS stamps failed logins `critical` by default.

## Current config snapshot

| Area | State |
|---|---|
| `/ip address` | `0: 192.168.88.1/24 bridge` (defconf fallback) · `1: 192.168.68.4/22 bridge` |
| `/ip route` | default via `192.168.68.1` (**duplicate — remove one**) · connected `68.0/22`, `88.0/24` |
| `/ip dns` | servers `192.168.68.1` |
| NTP client | enabled, `pool.ntp.org`, unicast |
| Services | ssh / www / winbox on · ftp / telnet / www-ssl off · api / api-ssl on (optional) |

## Remaining Phase A

### Step 5 — bench test (at the desk)
One device at a time: plug in → it should get a lease from the TP-Link in `192.168.68.50–71.250` and reach
the internet. Label ports as you go — that map is Phase B's blueprint.

### Step 6 — move to the basement
Uplink (TP-Link LAN port or wall jack) → **ether1**. Verify from upstairs: ping 68.4, WebFig, leases.
**Open question:** what else is plugged into the switch? Probes see the whole LAN through it, so an uplink
already exists at the desk — identify it before moving anything.

### Cleanup (after ~48 h stable)
1. PC: `sudo ip addr del 192.168.88.2/24 dev enp5s0` (volatile anyway — gone on reboot).
2. Switch: `/ip address print` → find 88.1's number → `/ip address remove <n>` (keep it ~48 h first).
3. Save: `/system backup save name=phase-a` + `/export file=phase-a`.
4. Recovery: Winbox Neighbors finds the switch by MAC even with a broken IP config; reset button is last resort.

## Notes / open items (review)

- [ ] **RouterOS update pending**: 7.21.5 → 7.25.3 on the stable channel. Order: backup → RouterBOARD firmware (if `/system routerboard print` shows a newer `upgrade-firmware`) → `/system package update install` → reboot → verify.
- [ ] **Duplicate default route removed?** `/ip route print` should show ONE `As 0.0.0.0/0 via 192.168.68.1` + two connected routes.
- [ ] **NTP status left `waiting`?** `/system ntp client print` → expect `synchronizing`/synced.
- [ ] Optional: `/ip service set api disabled=yes` + `api-ssl` (no RouterOS API consumer yet).
- [ ] Optional: `/system clock set time-zone-name=America/Toronto` (local-time log timestamps).
- [ ] Browser moved to http://192.168.68.4 (still on the 88.1 fallback as of the last session).
- [ ] **What is plugged into the switch besides the PC?** Needed before step 6.
- [x] TP-Link DHCP reservation — **closed, not needed**: the pool starts at .50, so .4 can never be leased.
- [ ] Phase B (VLANs) deferred — runbook not written yet.

## Why these choices

| Decision | Why |
|---|---|
| Mgmt IP on `bridge`, `/22` | Factory config puts all ports in one bridge; /22 matches the real LAN size. |
| Static .4, no reservation | .4 sits outside the DHCP pool (.50–.250) → the router can never hand it out. Static territory. |
| Keep 88.1 until cleanup | Fallback door if the 68.4 config is ever broken; removed once proven. |
| Keep `discover` (MNDP) | Winbox's L2 discovery by MAC — part of the recovery parachute. |
| Route/DNS are mgmt-plane only | The switch bridges LAN traffic IP-agnostically; it routes nothing for other devices. |

## Phase B (deferred)

VLANs (management / storage / app segmentation) — separate runbook when picked up. The port map from
step 5's labeling is the input.
