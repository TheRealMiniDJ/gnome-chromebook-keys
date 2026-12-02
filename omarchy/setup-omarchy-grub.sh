#!/usr/bin/env bash
# Add a temporary GRUB entry that boots the Omarchy ISO from the Ubuntu
# filesystem, without a USB stick. This does not change any partition.
#
# Run as root:
#   sudo ./omarchy/setup-omarchy-grub.sh
#
# The entry boots Omarchy's live system with copytoram=y. That loads the live
# system into RAM so the eMMC can be prepared from inside the live session.
set -euo pipefail

ISO="${1:-/home/deminidj/Downloads/omarchy-4.5.0-x86.iso}"
EXPECTED_SHA256="5d6288bc57f96f6231719830457582c846a2291985201c36a9a7d1216978b00f"
CUSTOM="/etc/grub.d/40_custom"
DEFAULT="/etc/default/grub"

[[ $(id -u) -eq 0 ]] || {
  echo "Run this script with sudo." >&2
  exit 1
}

[[ -f $ISO ]] || {
  echo "ISO not found: $ISO" >&2
  exit 1
}

echo "==> Checking ISO size and SHA-256"
SIZE=$(stat -c %s "$ISO")
[[ $SIZE -eq 6540910592 ]] || {
  echo "Unexpected ISO size: $SIZE bytes (expected 6540910592)." >&2
  echo "The download may still be running or incomplete." >&2
  exit 1
}
ACTUAL_SHA256=$(sha256sum "$ISO" | awk '{print $1}')
[[ $ACTUAL_SHA256 == "$EXPECTED_SHA256" ]] || {
  echo "SHA-256 mismatch." >&2
  echo "expected: $EXPECTED_SHA256" >&2
  echo "actual:   $ACTUAL_SHA256" >&2
  exit 1
}

ROOT_UUID=$(findmnt -no UUID /)
[[ -n $ROOT_UUID ]] || {
  echo "Could not determine the root filesystem UUID." >&2
  exit 1
}

echo "==> Adding the Omarchy live entry to $CUSTOM"
# Remove an older copy of this entry, if present, so reruns stay idempotent.
if grep -q "Omarchy 4.5.0 ISO (live, RAM)" "$CUSTOM" 2>/dev/null; then
  cp -a "$CUSTOM" "$CUSTOM.bak.$(date +%Y%m%d-%H%M%S)"
  sed -i '/^menuentry .Omarchy 4\.5\.0 ISO (live, RAM)/,/^}/d' "$CUSTOM"
fi

cat >> "$CUSTOM" <<EOF

menuentry 'Omarchy 4.5.0 ISO (live, RAM)' --class omarchy --class gnu-linux --class os {
    insmod part_gpt
    insmod ext2
    insmod loopback
    insmod iso9660
    set isofile='$ISO'
    search --no-floppy --file --set=root \$isofile
    loopback loop \$isofile
    linux (loop)/arch/boot/x86_64/vmlinuz-linux-omarchy img_dev=/dev/disk/by-uuid/$ROOT_UUID img_loop=\$isofile archisobasedir=arch copytoram=y
    initrd (loop)/arch/boot/x86_64/initramfs-linux-omarchy.img
}
EOF

echo "==> Making the GRUB menu visible for the next boot"
if ! grep -q '^GRUB_TIMEOUT=10$' "$DEFAULT"; then
  cp -a "$DEFAULT" "$DEFAULT.bak.$(date +%Y%m%d-%H%M%S)"
  sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=10/' "$DEFAULT"
fi
sed -i 's/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/' "$DEFAULT"

echo "==> Updating GRUB"
update-grub

echo
echo "Done. Reboot and choose 'Omarchy 4.5.0 ISO (live, RAM)'."
echo "The live system is read-only and does not install anything by itself."
