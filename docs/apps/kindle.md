# Kindle (jailbroken, KOReader)

Uses the LAN NodePorts on home WiFi. Nothing works away from home without Tailscale on the Kindle.

- Kavita OPDS: `http://192.168.68.62:30500/api/opds/<key>` (Kavita → Settings → 3rd Party Clients; swap in the IP for the host)
- Kavita progress sync: `http://192.168.68.62:30500/api/koreader/<key>` (user = your Kavita user, any password)
- Calibre OPDS: `http://192.168.68.62:30083/opds` (CWA login)
- Suwayomi: `http://192.168.68.62:30456`, via the `suwayomi.koplugin` from the App Store plugin, Basic auth

## Gotchas
- OPDS "Catalog not found": test the URL in a desktop browser, and check OPDS is enabled in Kavita.
- Kavita "Authentication required": resetting the API key kills old URLs. Copy it again.
- KOReader can only use one sync server. Use Kavita's.
