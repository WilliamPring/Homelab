#!/usr/bin/env bash
# check-vpn.sh — is qBittorrent's traffic really going through Mullvad? (docs/apps/qbittorrent.md)
#
# Run on the k3s master:   bash scripts/check-vpn.sh            # the four quick checks
#                          bash scripts/check-vpn.sh --killswitch   # + drop the tunnel and prove nothing leaks
#
# Checks, all from INSIDE the qbittorrent container (that is where torrent traffic starts):
#   1. Mullvad says we are connected through it
#   2. the pod's public IP is NOT this house's IP (compared with the node's own public IP)
#   3. DNS goes to Gluetun (127.0.0.1), not CoreDNS — otherwise the ISP sees every tracker lookup
#   4. DNS still resolves (Gluetun's DNS-over-TLS works)
#   5. (--killswitch) tun0 down → the pod has NO internet at all, then the tunnel comes back
# The one check this can't do: what PEERS see. For that, the ipleak.net torrent test in the doc.
set -uo pipefail

KUBECTL="${KUBECTL:-sudo k3s kubectl}"
NS=media
DEPLOY=deploy/qbittorrent
Q() { $KUBECTL -n "$NS" exec "$DEPLOY" -c qbittorrent -- "$@"; }
G() { $KUBECTL -n "$NS" exec "$DEPLOY" -c gluetun -- "$@"; }

FAILS=0
pass() { printf '  \e[32mPASS\e[0m %s\n' "$1"; }
fail() { printf '  \e[31mFAIL\e[0m %s\n' "$1"; FAILS=$((FAILS + 1)); }

echo "== 0. pod"
$KUBECTL -n "$NS" get pod -l app=qbittorrent -o wide || { echo "cannot reach the cluster"; exit 2; }

echo "== 1. Mullvad connected"
MULLVAD="$(Q curl -s -m 15 https://am.i.mullvad.net/connected)"
if [[ "$MULLVAD" == *"You are connected to Mullvad"* ]]; then pass "$MULLVAD"; else fail "not via Mullvad: ${MULLVAD:-no answer}"; fi

echo "== 2. public IP is not home"
POD_IP="$(Q curl -s -m 15 https://am.i.mullvad.net/ip)"
HOME_IP="$(curl -s -m 15 https://am.i.mullvad.net/ip)"     # the node's own IP = the house
if [[ -z "$POD_IP" ]]; then
  fail "pod has no public IP answer (tunnel down?)"
elif [[ "$POD_IP" == "$HOME_IP" ]]; then
  fail "pod IP $POD_IP == home IP $HOME_IP — LEAKING"
else
  pass "pod $POD_IP  ≠  home ${HOME_IP:-unknown}"
fi

echo "== 3. DNS goes to Gluetun"
# shellcheck disable=SC2016  # $2 is awk's field, not a shell variable
NAMESERVERS="$(Q awk '/^nameserver/ {print $2}' /etc/resolv.conf | tr '\n' ' ')"
if [[ "$NAMESERVERS" == "127.0.0.1 " ]]; then pass "nameserver 127.0.0.1 only"; else fail "nameservers: $NAMESERVERS (10.43.0.10 = DNS leak via CoreDNS)"; fi

echo "== 4. DNS resolves"
if Q sh -c 'getent hosts mullvad.net || nslookup mullvad.net' >/dev/null 2>&1; then pass "mullvad.net resolves"; else fail "lookups fail (Gluetun DNS down?)"; fi

if [[ "${1:-}" == "--killswitch" ]]; then
  echo "== 5. kill switch: tun0 down → no internet"
  G ip link set tun0 down
  if Q curl -s -m 10 https://am.i.mullvad.net/ip >/dev/null; then
    fail "internet still works with the tunnel DOWN — the kill switch is broken"
  else
    pass "no internet without the tunnel"
  fi
  echo "   waiting for Gluetun to rebuild the tunnel (up to 2 min)…"
  BACK=no
  for _ in $(seq 24); do
    sleep 5
    if [[ "$(Q curl -s -m 5 https://am.i.mullvad.net/connected 2>/dev/null)" == *"connected to Mullvad"* ]]; then
      BACK=yes; break
    fi
  done
  if [[ $BACK == yes ]]; then pass "tunnel back"; else fail "tunnel not back after 2 min — check: $KUBECTL -n $NS logs $DEPLOY -c gluetun --tail=40"; fi
fi

echo
if [[ $FAILS -eq 0 ]]; then
  echo "VPN OK — now do the ipleak.net torrent test once (docs/apps/qbittorrent.md)"
else
  echo "VPN CHECK FAILED ($FAILS) — stop qBittorrent until fixed: $KUBECTL -n $NS scale $DEPLOY --replicas=0"
  exit 1
fi
