# Cheatsheet

On the nodes: `alias k='sudo k3s kubectl'`. On the laptop, `k9s` does most of this with arrow keys.

## Everyday kubectl
```bash
k get pods -A -o wide                                   # everything + which node
k describe pod -n <ns> <pod>                            # why Pending/CrashLoop (events at the bottom)
k logs -n <ns> deploy/<name> --tail=50                  # add -f to follow, --previous after a crash
k exec -it -n <ns> deploy/<name> -- sh                  # shell inside
k rollout restart deploy/<name> -n <ns>                 # restart cleanly
k scale deploy/<name> -n <ns> --replicas=0              # park an app
k -n <ns> annotate externalsecret <name> force-sync=$(date +%s) --overwrite   # re-read OpenBao now
k get events -A --sort-by=.lastTimestamp | tail -30     # what just happened, cluster-wide
k describe node <name> | grep -A6 Conditions            # DiskPressure / MemoryPressure
k top pods -A --sort-by=memory                          # RAM hogs
k get endpoints -n <ns> <svc>                           # empty = Service matches no ready pod
```

## Ansible (laptop, in `ansible/`)
```bash
ansible all -m ping                       # reachable?
ansible-playbook site.yml -K              # run everything; --limit master, --check only on a set-up cluster
ansible <host> -m raw -a "apt-get update && apt-get install -y python3 sudo curl" -K --become   # fresh node
```

## Node
```bash
sudo journalctl -u k3s -f                 # workers: k3s-agent
sudo k3s crictl rmi --prune               # free disk from unused images
df -h / ; free -h
sudo lvextend -L +30G /dev/<vg>/<lv> && sudo resize2fs /dev/<vg>/<lv>   # grow a volume
```
