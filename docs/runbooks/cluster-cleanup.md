# Cluster cleanup

Removing an app from git doesn't remove it from the cluster. LOOK first, then delete. Run on the master with `alias k='sudo k3s kubectl'`.

## Rules
- Never `k delete ns monitoring`: Gatus, Bark and the live Grafana stack are there.
- The old monitoring stack used the same names as the current one. Only `k -n monitoring delete secret grafana-admin` is left from it.
- Database rows, NFS folders and Retain PVs stay unless you delete them by hand. That's the backup.

## Removal template (per app)
```bash
k get application -n argocd <app>; k get all,ingress,pvc,secret,certificate -n <ns> | grep -i <app>   # LOOK
k delete application -n argocd <app>                                    # Argo record only, no finalizer
k delete deploy,svc,ingress,pvc,secret -n <ns> -l app=<app>
k delete secret,certificate <app>-tls -n <ns> --ignore-not-found
```
Then by hand: the Cloudflare A record, the OpenBao `homelab/<app>` entry, the Valkey ACL user (`ACL DELUSER <app>` + `ACL SAVE`), open Renovate PRs.
Postgres, when sure: `su postgres -c "psql -c 'DROP DATABASE <app>;' -c 'DROP ROLE <app>;'"` and remove the `pg_hba.conf` line.

## Still to clean
- [ ] nitter (Sep 2026): `k delete ns nitter`
- [ ] Immich PG14 volume: check `k get deploy -n media immich-postgres -o jsonpath='{..claimName}'` says `immich-postgres-data-v16`, then `k delete pvc -n media immich-postgres-data` and remove the rollback note in `immich-prereqs/postgres.yaml`.
- [ ] Vaultwarden (Oct 2026): export the vault first. Label `app.kubernetes.io/instance=vaultwarden` in `apps`; secrets `vaultwarden-db vaultwarden-admin vault-tls`; DNS `vault`; DB `vaultwarden` kept.
- [ ] Komf (Nov 2026), in `media`: `deploy/komf svc/komf ingress/komf configmap/komf-config pvc/komf-config secret/komf-secret`; DNS `komf`; optionally reset the Kavita API key.
- [ ] RomM (Nov 2026), in `media`: `deploy/romm svc/romm ingress/romm`, PVCs `romm-library romm-assets romm-resources`, `secret/romm-secret`, PVs `romm-library-nfs romm-assets-nfs` (Retain, NFS folders stay); DNS `roms`; Valkey user `romm`; DB `romm` kept.
- [ ] Ghostfolio (Nov 2026), in `apps`, label `app=ghostfolio`; DNS `portfolio`; DB `ghostfolio` kept (`pg_dump ghostfolio` first if you want it).
- [ ] Actual (Dec 2026), in `apps`, label `app=actual`: export the budget first (in the app: Settings → Export). Then `k delete deploy,svc,ingress,pvc -n apps -l app=actual`, `k delete secret,certificate actual-tls -n apps --ignore-not-found`, `k delete pv actual-data-nfs` (Retain: the files on .50 `/data/actual` stay); DNS `actual`.
- [ ] Karakeep (Dec 2026), in `apps`, label `app=karakeep`: export bookmarks first (Settings → Import / Export). Then `k delete deploy,svc,ingress,pvc -n apps -l app=karakeep` (includes `karakeep-meili`), `k delete externalsecret,secret karakeep-secret -n apps`, `k delete secret,certificate karakeep-tls -n apps --ignore-not-found`, `k delete pv karakeep-data-nfs` (files on .50 `/data/karakeep` stay); DNS `karakeep`; OpenBao `bao kv metadata delete homelab/karakeep` and `bao kv patch homelab/homepage` without `HOMEPAGE_VAR_KARAKEEP_KEY` (optional, it is no longer read); close open Karakeep Renovate PRs (e.g. the karakeep-chrome 157 one).
- [ ] Stale certs: every `k get certificate -A` entry should match a live Ingress host.
- [ ] Laptop: `git stash list`, drop the old "kube pro stk" stash.

## Argo apps live but not in git
```bash
k get applications -n argocd -o name | sed 's|.*/||' | sort > /tmp/live.txt
ls -d kubernetes/apps/*/* | xargs -n1 basename | sort > /tmp/git.txt
comm -23 /tmp/live.txt /tmp/git.txt
```

Done when `k get applications -n argocd` matches `kubernetes/apps/*/*` and every certificate is READY.
