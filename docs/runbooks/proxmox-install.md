# Proxmox install

LAN `192.168.68.0/24`, gateway `.1`. Hosts: `pve-a.home.arpa` `.10` (16GB), `pve-b.home.arpa` `.11` (32GB). Don't use `.74` (the Arch box) or `192.168.122.x` (libvirt NAT).

1. USB: `sudo dd if=proxmox-ve_*.iso of=/dev/sdX bs=4M status=progress oflag=sync` (whole device, check size with `lsblk`).
2. Installer: disk filesystem **ext4** (ZFS eats half the RAM), timezone `America/Toronto`.
3. Network screen, exactly: FQDN `pve-a.home.arpa`, IP `192.168.68.10/24`, gateway and DNS `192.168.68.1`. This is the screen that went wrong the first time.
4. Open `https://192.168.68.10:8006`, log in as `root` (Linux PAM), dismiss the subscription popup.
5. Free repo:
   ```bash
   sed -i 's/^deb/#deb/' /etc/apt/sources.list.d/pve-enterprise.list /etc/apt/sources.list.d/ceph.list
   echo "deb http://download.proxmox.com/debian/pve $(. /etc/os-release; echo $VERSION_CODENAME) pve-no-subscription" > /etc/apt/sources.list.d/pve-no-subscription.list
   apt update && apt -y full-upgrade
   ```
6. Upload a Debian ISO, create the VM, point the Ansible inventory at it. (Guests are becoming code: `docs/platform/opentofu-proxmox.md`. Create new ones there.)

Wrong subnet after install: check `ip a` (vmbr0), fix `/etc/network/interfaces` and `/etc/hosts`, reboot.
