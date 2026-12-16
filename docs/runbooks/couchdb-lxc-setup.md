# CouchDB LXC (Obsidian LiveSync)

`https://couchdb.williampring.ca`, LXC on pve-a at `192.168.68.8`. CouchDB on localhost, nginx for TLS, acme.sh for the cert, Tailscale for the phone.

1. LXC: debian-12, 1 core, 1GB RAM, 10GB, static `192.168.68.8/24`, unprivileged. For Tailscale, add to `/etc/pve/lxc/<CTID>.conf` on the host, then `pct restart <CTID>`:
   ```
   lxc.cgroup2.devices.allow: c 10:200 rwm
   lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file
   ```
2. Install CouchDB from the apache.jfrog.io repo. Prompts: standalone, bind `127.0.0.1`, user `admin`.
3. `/opt/couchdb/etc/local.d/10-livesync.ini`, then `systemctl restart couchdb`. Without it Obsidian can't connect.
   ```ini
   [couchdb]
   single_node = true
   max_document_size = 50000000
   [chttpd]
   require_valid_user = true
   max_http_request_size = 4294967296
   [chttpd_auth]
   require_valid_user = true
   [httpd]
   enable_cors = true
   [cors]
   credentials = true
   origins = app://obsidian.md,capacitor://localhost,http://localhost
   headers = accept, authorization, content-type, origin, referer
   methods = GET, PUT, POST, HEAD, DELETE
   ```
4. Cert: install acme.sh, `export CF_Token=…`, `acme.sh --issue --dns dns_cf -d couchdb.williampring.ca`, then `--install-cert` to `/etc/nginx/certs/couchdb.{key,crt}` with `--reloadcmd "systemctl reload nginx"`. It auto-renews.
5. nginx: a `listen 443 ssl` server for that name with those certs, `proxy_pass http://127.0.0.1:5984`, `proxy_buffering off`. Remove the default site, `nginx -t && systemctl reload nginx`.
6. `tailscale up`, then a Cloudflare A record `couchdb` → its 100.x IP, grey cloud.
7. Create the DB: `curl -X PUT https://admin:PASSWORD@couchdb.williampring.ca/obsidiannotes`
8. Obsidian on the Mac: Self-hosted LiveSync → URI above, `admin`, database `obsidiannotes`, set an E2E passphrase. iPhone: import with "Copy setup URI".

Every device has a full copy, so a dead LXC just means re-sync. Run compaction now and then.
