# RomM (removed Nov 2026)

ROM library with in-browser emulation. Was `roms.williampring.ca`, NodePort 30808, namespace `media`.

Left behind:
- ROMs `/data/roms` and saves `/data/romm-assets` on NFS (192.168.68.50)
- `romm` database on Postgres `.7`, `romm` user on Valkey `.103`

To bring it back, restore the manifests from git history (the commit before "remove romm").
