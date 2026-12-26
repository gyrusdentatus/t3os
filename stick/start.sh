#!/bin/sh
# The end of the setup on a ready Ubuntu image, after `late.sh /`. The PC installer restarts here.
# An image is running already, so give the new files to it, and start the first boot.
set -eux

# The passwords and keys were on a partition that every computer can read. A new, empty file
# stays, or cloud-init would look for other sources at each start.
forget() {
  disk=$(findfs "LABEL=$1") || return 0
  dir=$(mktemp -d)
  mount "$disk" "$dir"
  if [ -e "$dir/user-data" ]; then
    size=$(wc -c <"$dir/user-data")
    head -c "$size" /dev/zero >"$dir/user-data"
    sync
    printf '#cloud-config\n' >"$dir/user-data"
  fi
  umount "$dir"
  rmdir "$dir"
}
forget system-boot # the Raspberry Pi
forget CIDATA      # a virtual machine

systemctl daemon-reload
systemctl try-restart ssh.service
systemctl start t3os-firewall.service
netplan apply
systemctl start t3os-wifi.service
systemctl start --no-block t3os-firstboot.service
rm -rf /run/t3os /run/t3os.tar.gz
