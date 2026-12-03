#!/usr/bin/env bash
# Add a temporary GRUB entry that boots Ubuntu's dracut initramfs shell.
#
# This is only used to run omarchy/offline-shrink.sh while the old Ubuntu root
# is NOT mounted. It does not change any partition.
#
# Run as root:
#   sudo ./omarchy/setup-omarchy-grub.sh
#
# The entry stops at the dracut pre-mount breakpoint, so /dev/mmcblk0p2 is
# still unmounted. From that shell run:
#
#   mkdir -p /mnt
#   mount -o ro /dev/mmcblk0p2 /mnt
#   cp /mnt/home/deminidj/Documenten/Standaardproject/omarchy/offline-shrink.sh /tmp/
#   umount /mnt
#   sh /tmp/offline-shrink.sh
set -euo pipefail

CUSTOM="/etc/grub.d/40_custom"
DEFAULT="/etc/default/grub"

[[ $(id -u) -eq 0 ]] || {
  echo "Run this script with sudo or pkexec." >&2
  exit 1
}

ROOT_UUID=$(findmnt -no UUID /)
[[ -n $ROOT_UUID ]] || {
  echo "Could not determine the root filesystem UUID." >&2
  exit 1
}

KVER=$(uname -r)
[[ -f /boot/vmlinuz-$KVER && -f /boot/initrd.img-$KVER ]] || {
  echo "Kernel or initramfs not found for $KVER." >&2
  exit 1
}

echo "==> Backing up GRUB configuration"
cp -a "$CUSTOM" "$CUSTOM.bak.$(date +%Y%m%d-%H%M%S)"
cp -a "$DEFAULT" "$DEFAULT.bak.$(date +%Y%m%d-%H%M%S)"

echo "==> Replacing the Omarchy initramfs GRUB entry"
# Remove an older copy of this block, if present, so reruns stay idempotent.
sed -i '/^# BEGIN OMARCHY INITRAMFS ENTRY$/,/^# END OMARCHY INITRAMFS ENTRY$/d' "$CUSTOM"
# Also remove the old copytoram=y live entry from the abandoned first attempt.
sed -i '/^menuentry .Omarchy 4\.5\.0 ISO (live, RAM)/,/^}/d' "$CUSTOM" 2>/dev/null || true

cat >>"$CUSTOM" <<EOF

# BEGIN OMARCHY INITRAMFS ENTRY
menuentry 'Ubuntu (initramfs shell - Omarchy prep)' --id 'omarchy-initramfs-shell' {
    insmod gzio
    insmod part_gpt
    insmod ext2
    search --no-floppy --fs-uuid --set=root $ROOT_UUID
    linux /boot/vmlinuz-$KVER root=UUID=$ROOT_UUID ro quiet splash rd.break=pre-mount
    initrd /boot/initrd.img-$KVER
}
# END OMARCHY INITRAMFS ENTRY
EOF

echo "==> Making the GRUB menu visible for the next boot"
if grep -q '^GRUB_TIMEOUT_STYLE=' "$DEFAULT"; then
  sed -i 's/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/' "$DEFAULT"
else
  echo 'GRUB_TIMEOUT_STYLE=menu' >>"$DEFAULT"
fi
if grep -q '^GRUB_TIMEOUT=' "$DEFAULT"; then
  sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=15/' "$DEFAULT"
else
  echo 'GRUB_TIMEOUT=15' >>"$DEFAULT"
fi

echo "==> Updating GRUB"
update-grub

echo
echo "Done. Reboot and choose:"
echo "  Ubuntu (initramfs shell - Omarchy prep)"
echo
echo "At the dracut shell prompt, follow the instructions at the top of"
echo "omarchy/offline-shrink.sh."
