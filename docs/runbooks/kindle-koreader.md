# Kindle (jailbroken, KOReader)

Uses LAN NodePorts on home WiFi. Nothing works away from home without Tailscale.

- Kavita OPDS: `http://192.168.68.62:30500/api/opds/<key>` (Kavita → Settings → 3rd Party Clients)
- Kavita progress sync: `http://192.168.68.62:30500/api/koreader/<key>` (user = your Kavita user)
- Calibre OPDS: `http://192.168.68.62:30083/opds` (CWA login)
- Suwayomi: `http://192.168.68.62:30456` (via `suwayomi.koplugin` from App Store, Basic auth)