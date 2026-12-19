# Karakeep (removed Dec 2026)

Bookmarks with an archived copy of each page. Was `karakeep.williampring.ca`, NodePort 30300, namespace `apps`. One pod: karakeep, headless Chrome, Meilisearch.

Left behind:
- The SQLite DB and archived pages on NFS `192.168.68.50:/data/karakeep`, served by the Retain PV `karakeep-data-nfs`. To keep the bookmarks, export them from the app first (Settings → Import / Export).
- The search index PVC `karakeep-meili` (local-path, rebuildable, can be deleted).
- The OpenBao entry `homelab/karakeep` (`NEXTAUTH_SECRET`, `MEILI_MASTER_KEY`), and `HOMEPAGE_VAR_KARAKEEP_KEY` in `homelab/homepage`. The Homepage ExternalSecret no longer reads that key.
- Live cluster objects and the Cloudflare `karakeep` record. See `../runbooks/cluster-cleanup.md`.

It was never moved to TrueNAS. To bring it back, restore `kubernetes/apps/apps/karakeep/`, `docs/apps/karakeep.md` and the Renovate rules for Meilisearch and karakeep-chrome from git history (the commit before "remove actual and karakeep").
