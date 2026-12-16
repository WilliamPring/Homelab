# Bark

iOS push via Apple APNs. It's the only alert channel (Gatus, Argo deploys, Alertmanager via `bark-relay`). The phone doesn't need Tailscale to receive pushes.

- Manifests: `kubernetes/apps/monitoring/bark/`, namespace `monitoring`, NodePort `30889`
- Senders post in-cluster to `http://bark.monitoring.svc.cluster.local:8080/push`
- No Ingress or cert on purpose: `https://bark.williampring.ca` → Cloudflare tunnel → NPMplus → `<node-LAN-IP>:30889` (used only to register the phone)
- Device keys live on a 1Gi PVC

## Setup
1. Sync, then `curl -s http://<node-LAN-IP>:30889/ping` should return pong.
2. NPMplus proxy host `bark.williampring.ca` → scheme **http** (not https), a current node IP (`kubectl get nodes -o wide`), port 30889.
3. Bark app → Servers → add `https://bark.williampring.ca` → copy the device key.
4. Put the key in every sender (inline on purpose for now):
   - `kubernetes/apps/monitoring/gatus/deployment.yaml` → `BARK_DEVICE_KEY`
   - `kubernetes/bootstrap/argocd/argocd-notifications-cm.yaml` → `barkDeviceKey`
   - `kubernetes/apps/monitoring/kube-prometheus-stack/bark-relay.yaml` → `BARK_DEVICE_KEY`
   - Proxmox → Datacenter → Notifications → webhook secret `device_key` (not in git)
   - Proxmox `/root/.bark-key` (not in git)
5. Sync gatus and restart it, then `sudo k3s kubectl apply -k kubernetes/bootstrap/argocd/ -n argocd`.
6. Test:
   ```bash
   curl -s -X POST http://192.168.68.62:30889/push -H 'Content-Type: application/json' \
     -d '{"device_key":"<KEY>","title":"homelab","body":"hello"}'
   ```

## Gotchas
- Reinstalling the Bark app gives a new key and kills the old one. Pushes just stop, with no error. Update every place in step 4, especially the two on Proxmox.
- Nothing can alert you when Bark itself is down. Its Gatus endpoint is dashboard-only (`alerts: []`).
- CrashLoop "invalid option": `args:` replaces the image's CMD, so it must start with `bark-server`.
- `/ping` works but no push arrives: wrong device key. Check the gatus and bark logs.
