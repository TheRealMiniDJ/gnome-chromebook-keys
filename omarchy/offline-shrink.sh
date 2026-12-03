#!/bin/sh
# Prepare the eMMC for an Omarchy install without a USB stick.
#
# What this does:
#   1. Copies e2fsprogs/parted from the Ubuntu root into the initramfs RAM.
#   2. Deletes Ubuntu-only data (Snap, Flatpak, apt cache, logs, /tmp, ...).
#   3. Shrinks the ext4 root on /dev/mmcblk0p2 while it is NOT mounted.
#   4. Creates an 8 GiB ext4 staging partition (/dev/mmcblk0p3) at the end.
#   5. Copies the Omarchy ISO, the personal backup and this repo to p3.
#   6. Writes a GRUB menu on p3 and points the old ESP at it.
#
# It does NOT delete p1 or p2. After this script you boot the ISO from p3.
# From the live ISO you then delete only p2 (the old Ubuntu root); p1 (the old
# ESP) keeps GRUB working and p3 keeps the ISO and the backup.
#
# How to run it:
#   Reboot. In GRUB choose "Ubuntu (initramfs shell - Omarchy prep)" (or edit
#   the normal Ubuntu entry and append " rd.break=pre-mount" to the "linux"
#   line), then boot.
#   At the dracut shell prompt run:
#
#     mkdir -p /mnt
#     mount -o ro /dev/mmcblk0p2 /mnt
#     cp /mnt/home/deminidj/Documenten/Standaardproject/omarchy/offline-shrink.sh /tmp/
#     umount /mnt
#     sh /tmp/offline-shrink.sh
#
# The script asks you to type YES before changing anything.
set -eu

DISK=/dev/mmcblk0
PART=${DISK}p2
ESP=${DISK}p1
STAGE=${DISK}p3
MNT_OLD=/mnt/omarchy-old
MNT_STAGE=/mnt/omarchy-stage
MNT_ESP=/mnt/omarchy-esp
TOOLS=/tmp/omarchy-tools

MIB=$((1024 * 1024))
GIB=$((1024 * 1024 * 1024))

P2_UUID=8cfaa609-691f-4393-a171-716b4e3ba119
STAGE_UUID=0f0f0f0f-1111-2222-3333-444444444444
STAGE_LABEL=OMARCHY_STAGE
STAGE_GIB=8
ISO_PATH=/home/deminidj/Downloads/omarchy-4.5.0-x86.iso
ISO_SHA=5d6288bc57f96f6231719830457582c846a2291985201c36a9a7d1216978b00f
BACKUP_NAME=omarchy-backup-20261202-v2.tar.zst
BACKUP_SHA=78346c96dd87b186dc5feb87786ba7d6208ca66020b02d04fb85553d4b9bd6d6
REPO_PATH=/home/deminidj/Documenten/Standaardproject
KEYBINDS_PATH=/home/deminidj/gnome-keybindings-backup.txt

log() { echo; echo "==> $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" = "0" ] || die "run this as root (from the initramfs)"
[ -b "$DISK" ] || die "$DISK not found. Is this the right machine?"
[ -b "$PART" ] || die "$PART not found."
[ -b "$ESP" ] || die "$ESP not found."

# The script must not run while the old root is mounted. In the dracut
# initramfs with rd.break=pre-mount it is not. Refuse to continue otherwise.
if grep -q "[[:space:]]$PART[[:space:]]" /proc/mounts 2>/dev/null; then
  die "$PART is mounted. Boot with rd.break=pre-mount, or unmount it first."
fi
if ! grep -q "rd.break=pre-mount" /proc/cmdline 2>/dev/null; then
  if grep -q "root=UUID=$P2_UUID" /proc/cmdline 2>/dev/null ||
     grep -q "root=$PART" /proc/cmdline 2>/dev/null; then
    die "This is a normal Ubuntu boot. Reboot with rd.break=pre-mount."
  fi
fi

mkdir -p "$TOOLS" "$MNT_OLD" "$MNT_STAGE" "$MNT_ESP"

DISK_B=$(( $(cat /sys/class/block/mmcblk0/size) * 512 ))
P1_SIZE_B=$(( $(cat /sys/class/block/mmcblk0p1/size) * 512 ))
P2_SIZE_B=$(( $(cat /sys/class/block/mmcblk0p2/size) * 512 ))
FREE_AFTER_DELETE=$(( DISK_B - P1_SIZE_B - STAGE_GIB * GIB ))

if [ "$FREE_AFTER_DELETE" -lt $((32 * GIB)) ]; then
  die "after deleting p2 only ${FREE_AFTER_DELETE} bytes would be free; the installer needs 32 GiB"
fi

cat <<EOF
Disk:                 $DISK
  size:               $DISK_B bytes
  p1 (old ESP):       $P1_SIZE_B bytes
  p2 (old Ubuntu):    $P2_SIZE_B bytes
After deleting p2 the free region will be $FREE_AFTER_DELETE bytes
($(( FREE_AFTER_DELETE / GIB )) GiB), which is enough for Omarchy (32 GiB).

The script will:
  - delete Snap, Flatpak, apt caches, /tmp, logs and the extracted ISO trees;
  - shrink the ext4 filesystem and p2 (the ISO stays on p2 for now);
  - create p3 ($STAGE_GIB GiB) and copy the ISO + backup + repo to it;
  - point the old ESP's GRUB at p3.

It will NOT delete p1 or p2. Nothing is written until you type YES.

EOF

printf 'Type YES to continue: '
read -r answer
[ "$answer" = "YES" ] || die "aborted by user"

# ---------------------------------------------------------------------------
# 1. Copy the tools and their libraries into the initramfs tmpfs.
# ---------------------------------------------------------------------------
log "Copying filesystem and partition tools into RAM"
mount -o ro "$PART" "$MNT_OLD" || die "cannot mount $PART read-only"

if [ ! -f "$MNT_OLD$ISO_PATH" ]; then
  umount "$MNT_OLD" || true
  die "ISO not found at $ISO_PATH"
fi
if [ ! -f "$MNT_OLD/home/deminidj/$BACKUP_NAME" ]; then
  umount "$MNT_OLD" || true
  die "backup not found at /home/deminidj/$BACKUP_NAME"
fi

for tool in e2fsck resize2fs mke2fs parted partprobe; do
  cp "$MNT_OLD/usr/sbin/$tool" "$TOOLS/$tool" || die "cannot copy $tool"
done
cp "$MNT_OLD/lib64/ld-linux-x86-64.so.2" "$TOOLS/" ||
  die "cannot copy the dynamic loader"
cp "$MNT_OLD/etc/mke2fs.conf" "$TOOLS/" ||
  die "cannot copy mke2fs.conf"

for lib in \
  libext2fs.so.2 libe2p.so.2 libcom_err.so.2 libblkid.so.1 \
  libuuid.so.1 libparted.so.2 libdevmapper.so.1.02.1 \
  libreadline.so.8 libtinfo.so.6 libselinux.so.1 libudev.so.1 \
  libpcre2-8.so.0 libm.so.6 libc.so.6; do
  cp -L "$MNT_OLD/usr/lib/x86_64-linux-gnu/$lib" "$TOOLS/" ||
    die "cannot copy $lib"
done
cp -L "$MNT_OLD/lib64/ld-linux-x86-64.so.2" "$TOOLS/" 2>/dev/null || true
sync

run() {
  cmd=$1
  shift
  "$TOOLS/ld-linux-x86-64.so.2" --library-path "$TOOLS" "$TOOLS/$cmd" "$@"
}
export MKE2FS_CONFIG="$TOOLS/mke2fs.conf"

# Verify the source files before we start deleting anything on p2.
log "Verifying the ISO and the backup"
echo "$ISO_SHA  $MNT_OLD$ISO_PATH" | sha256sum -c - ||
  die "ISO checksum mismatch; aborting before any change"
echo "$BACKUP_SHA  $MNT_OLD/home/deminidj/$BACKUP_NAME" | sha256sum -c - ||
  die "backup checksum mismatch; aborting before any change"

umount "$MNT_OLD" || die "cannot unmount $PART"

# ---------------------------------------------------------------------------
# 2. Free Ubuntu-only data and shrink the filesystem.
# ---------------------------------------------------------------------------
if [ "$P2_SIZE_B" -gt $((22 * GIB)) ]; then
  log "Removing Snap, Flatpak, apt cache, /tmp, logs and extracted ISO trees"
  mount -o rw "$PART" "$MNT_OLD" || die "cannot mount $PART read-write"
  rm -rf \
    "$MNT_OLD/var/lib/snapd" \
    "$MNT_OLD/var/lib/flatpak" \
    "$MNT_OLD/var/cache/apt" \
    "$MNT_OLD/var/lib/apt/lists" \
    "$MNT_OLD/usr/src" \
    "$MNT_OLD/home/deminidj/snap" \
    "$MNT_OLD/home/deminidj/omarchy-inspect" \
    "$MNT_OLD/home/deminidj/.cache" \
    "$MNT_OLD/home/deminidj/.local/share/Trash"
  rm -rf "$MNT_OLD/var/log"/* 2>/dev/null || true
  rm -rf "$MNT_OLD/tmp"/* 2>/dev/null || true
  sync
  umount "$MNT_OLD" || die "cannot unmount $PART"

  log "Checking $PART"
  run e2fsck -f -y "$PART" || true

  SHRUNK=0
  # Start with a comfortable size rather than the absolute minimum. The old
  # root is deleted later anyway; it only has to make room for p3. Larger
  # candidates are tried if the cleanup did not free enough space.
  for pair in "23 25" "25 27" "27 29" "29 31" "31 33" "33 35"; do
    set -- $pair
    FS_GIB=$1
    PART_GIB=$2
    log "Trying: filesystem ${FS_GIB} GiB, partition end ${PART_GIB} GiB"
    if run resize2fs "$PART" "${FS_GIB}G"; then
      run e2fsck -f -y "$PART" || true
      # parted -s still refuses to shrink without an interactive "Yes".
      # ---pretend-input-tty lets us answer that prompt safely.
      printf 'Yes\nYes\nYes\n' |
        run parted ---pretend-input-tty "$DISK" unit GiB resizepart 2 "$PART_GIB" ||
        die "parted could not resize partition 2"
      run partprobe "$DISK" || true
      command -v udevadm >/dev/null 2>&1 && udevadm settle || true
      SHRUNK=1
      break
    fi
    log "That size is still too small; repairing and trying a larger one"
    run e2fsck -f -y "$PART" || true
  done
  [ "$SHRUNK" -eq 1 ] ||
    die "could not shrink the filesystem; p2 is still intact and Ubuntu should still boot"
else
  log "Partition 2 is already small; skipping the shrink"
fi

P2_SIZE_B=$(( $(cat /sys/class/block/mmcblk0p2/size) * 512 ))
P2_START_B=$(( $(cat /sys/class/block/mmcblk0p2/start) * 512 ))

# ---------------------------------------------------------------------------
# 3. Create the 8 GiB staging partition at the end of the disk.
# ---------------------------------------------------------------------------
if [ ! -b "$STAGE" ]; then
  P3_END=$(( DISK_B / MIB * MIB - MIB ))
  P3_START=$(( P3_END - STAGE_GIB * GIB ))
  P3_START=$(( (P3_START + MIB - 1) / MIB * MIB ))

  if [ "$P3_START" -le $(( P2_START_B + P2_SIZE_B )) ]; then
    die "p3 would overlap p2 (p2 ends at $(( P2_START_B + P2_SIZE_B )), p3 starts at $P3_START)"
  fi

  log "Creating staging partition p3 (${STAGE_GIB} GiB at the end of the disk)"
  run parted -s "$DISK" unit B mkpart primary ext4 "$P3_START" "$P3_END" ||
    die "parted could not create p3"
  run partprobe "$DISK" || true
  command -v udevadm >/dev/null 2>&1 && udevadm settle || true

  tries=0
  while [ ! -b "$STAGE" ] && [ "$tries" -lt 15 ]; do
    sleep 1
    tries=$((tries + 1))
  done
  [ -b "$STAGE" ] || die "$STAGE did not appear"
else
  log "Staging partition p3 already exists; it will be reformatted"
  umount "$STAGE" 2>/dev/null || true
fi

log "Formatting the staging partition"
# These features are deliberately conservative so the GRUB on the old ESP
# can read this filesystem. 64bit/metadata_csum_seed/orphan_file are not
# needed for an 8 GiB ISO carrier.
run mke2fs -t ext4 -F -L "$STAGE_LABEL" -U "$STAGE_UUID" \
  -O ^64bit,^metadata_csum_seed,^orphan_file "$STAGE" ||
  die "could not format $STAGE"

# ---------------------------------------------------------------------------
# 4. Copy the ISO, the backup, the listing and the repo to p3.
# ---------------------------------------------------------------------------
log "Mounting the old root and the staging partition"
mount -o ro "$PART" "$MNT_OLD" || die "cannot mount $PART"
mount "$STAGE" "$MNT_STAGE" || die "cannot mount $STAGE"

log "Copying the Omarchy ISO (about 6.1 GB; this takes a few minutes)"
cp "$MNT_OLD$ISO_PATH" "$MNT_STAGE/omarchy-4.5.0-x86.iso" ||
  die "could not copy the ISO"

log "Copying the clean backup, its file listing and the project repo"
cp "$MNT_OLD/home/deminidj/$BACKUP_NAME" "$MNT_STAGE/" ||
  die "could not copy the backup"
cp "$MNT_OLD/home/deminidj/$BACKUP_NAME.list" "$MNT_STAGE/" 2>/dev/null || true
cp -a "$MNT_OLD$REPO_PATH" "$MNT_STAGE/" || die "could not copy the repo"
cp "$MNT_OLD$KEYBINDS_PATH" "$MNT_STAGE/" 2>/dev/null || true

log "Verifying the copies on p3"
( cd "$MNT_STAGE" && echo "$ISO_SHA  omarchy-4.5.0-x86.iso" | sha256sum -c - ) ||
  die "ISO copy on p3 is corrupt"
( cd "$MNT_STAGE" && echo "$BACKUP_SHA  $BACKUP_NAME" | sha256sum -c - ) ||
  die "backup copy on p3 is corrupt"
( cd "$MNT_STAGE" && sha256sum omarchy-4.5.0-x86.iso "$BACKUP_NAME" > SHA256SUMS ) ||
  die "could not write SHA256SUMS"

# The live ISO can run this from /run/archiso/img_dev/delete-old-ubuntu.sh.
cat >"$MNT_STAGE/delete-old-ubuntu.sh" <<'EOS'
#!/bin/sh
set -eu
DISK=/dev/mmcblk0
echo "==> before"
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTTYPENAME "$DISK" || true
if findmnt -no SOURCE "${DISK}p2" >/dev/null 2>&1; then
  echo "ERROR: ${DISK}p2 is mounted; refusing to delete it" >&2
  exit 1
fi
if [ "$(blkid -s UUID -o value "${DISK}p2" 2>/dev/null)" != "8cfaa609-691f-4393-a171-716b4e3ba119" ]; then
  echo "ERROR: ${DISK}p2 does not have the old Ubuntu UUID; refusing to delete it" >&2
  exit 1
fi
if [ "$(blkid -s LABEL -o value "${DISK}p3" 2>/dev/null)" != "OMARCHY_STAGE" ]; then
  echo "ERROR: ${DISK}p3 is not the OMARCHY_STAGE partition; refusing to delete anything" >&2
  exit 1
fi
parted -s "$DISK" rm 2
partprobe "$DISK" || true
udevadm settle || true
echo "==> after"
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTTYPENAME "$DISK" || true
echo
echo "Deleted ${DISK}p2 (old Ubuntu root). p1 and p3 were left alone."
echo "Reboot, boot the Omarchy ISO again, and choose the free-space install."
EOS
chmod +x "$MNT_STAGE/delete-old-ubuntu.sh"

cat >"$MNT_STAGE/RESTORE.md" <<EOS
# Omarchy staging partition (p3)

This partition (label $STAGE_LABEL) contains:

- \`omarchy-4.5.0-x86.iso\` - the installer ISO
- \`$BACKUP_NAME\` - personal/config backup
- \`SHA256SUMS\` - checksums for both files
- \`Standaardproject/\` - repo with the F-key and AC-freeze scripts, the
  wallpapers and \`CHROMEBOOK-ALLES.txt\`
- \`delete-old-ubuntu.sh\` - deletes the old Ubuntu root (p2) from the live ISO

See \`Standaardproject/CHROMEBOOK-ALLES.txt\` for the complete checklist,
shortcuts, backup details and Hyprland notes.

## Boot the ISO again

The old ESP (p1) loads \`/boot/grub/grub.cfg\` from this partition. Choose
"Omarchy 4.5.0 ISO (staging)" at the GRUB menu.

## Delete the old Ubuntu root

From the live ISO press Ctrl+Alt+F2, log in as root (no password), then:

    sh /run/archiso/img_dev/delete-old-ubuntu.sh

This deletes only /dev/mmcblk0p2. Do not delete p1 or p3. Reboot, boot the
ISO again, and choose "Free space" for /dev/mmcblk0.

## Restore after the Omarchy install

    sudo mkdir -p /mnt/stage
    sudo mount /dev/mmcblk0p3 /mnt/stage
    cd /mnt/stage
    sha256sum -c SHA256SUMS
    sudo tar --zstd -xpf $BACKUP_NAME -C /home/deminidj

Then reapply the Chromebook fixes from \`/mnt/stage/Standaardproject\`.
These scripts were written for Ubuntu/GNOME, so review them before running:

- \`ac-freeze-workaround/install.sh\`: check the systemd unit and package names
  on Arch before installing it.
- \`gnome-keys/install.sh\`: the evdev/uinput remapper may still be useful, but
  the GNOME \`gsettings\` shortcut setup does not apply to Hyprland. Adapt the
  key bindings for Hyprland instead of running the installer blindly.

Inspect both scripts first:

    less /mnt/stage/Standaardproject/ac-freeze-workaround/install.sh
    less /mnt/stage/Standaardproject/gnome-keys/install.sh

## One-time passwords

The backup contains SSH and GPG keys. Check their permissions after restoring.
EOS

chown 1000:1000 "$MNT_STAGE/$BACKUP_NAME" "$MNT_STAGE/SHA256SUMS" 2>/dev/null || true
sync

# ---------------------------------------------------------------------------
# 5. Write the GRUB menu on p3.
# ---------------------------------------------------------------------------
log "Writing the GRUB menu on p3"
mkdir -p "$MNT_STAGE/boot/grub"
cat >"$MNT_STAGE/boot/grub/grub.cfg" <<EOF
set timeout=15
set timeout_style=menu
set default=0

menuentry 'Omarchy 4.5.0 ISO (staging)' --id 'omarchy-staging' {
    insmod part_gpt
    insmod ext2
    insmod loopback
    insmod iso9660
    search --no-floppy --fs-uuid --set=root $STAGE_UUID
    set isofile='/omarchy-4.5.0-x86.iso'
    loopback loop "\$isofile"
    linux (loop)/arch/boot/x86_64/vmlinuz-linux-omarchy archisobasedir=arch img_dev=UUID=$STAGE_UUID img_loop="\$isofile" copytoram=n initramfs_options=size=90% quiet splash xe.enable_panel_replay=0 initramfs_async=0 intel_idle.states_off=0x3fc
    initrd (loop)/arch/boot/x86_64/initramfs-linux-omarchy.img
}

menuentry 'Ubuntu (old root, only before deleting p2)' --id 'ubuntu-old' {
    insmod part_gpt
    insmod ext2
    search --no-floppy --fs-uuid --set=root $P2_UUID
    set prefix=(\$root)'/boot/grub'
    configfile \$prefix/grub.cfg
}
EOF

umount "$MNT_STAGE" || die "cannot unmount $STAGE"
umount "$MNT_OLD" || die "cannot unmount $PART"

# ---------------------------------------------------------------------------
# 6. Point the old ESP's GRUB wrapper at p3.
# ---------------------------------------------------------------------------
log "Pointing the old ESP at the staging GRUB menu"
mount "$ESP" "$MNT_ESP" || die "cannot mount $ESP"

WRAPPER="$MNT_ESP/EFI/ubuntu/grub.cfg"
[ -f "$WRAPPER" ] || die "$WRAPPER not found"
if [ ! -f "$WRAPPER.ubuntu-original" ]; then
  cp "$WRAPPER" "$WRAPPER.ubuntu-original" || die "cannot back up the ESP wrapper"
fi

cat >"$WRAPPER" <<EOF
# Load the staging GRUB menu from p3. If p3 is missing or unreadable, fall
# back to the original Ubuntu root (p2) so the machine still boots.
if search.fs_uuid $STAGE_UUID root; then
    set prefix=(\$root)'/boot/grub'
    if [ -f \$prefix/grub.cfg ]; then
        configfile \$prefix/grub.cfg
    fi
fi
search.fs_uuid $P2_UUID root
set prefix=(\$root)'/boot/grub'
configfile \$prefix/grub.cfg
EOF

sync
umount "$MNT_ESP" || die "cannot unmount $ESP"

log "Done"
cat <<EOF

The staging setup is ready:
  - p2 is now $(( $(cat /sys/class/block/mmcblk0p2/size) * 512 / GIB )) GiB
  - p3 holds the ISO, the backup and the repo
  - the old ESP loads the staging GRUB menu from p3

Next:
  1. Reboot:      reboot -f
  2. At the GRUB menu choose "Omarchy 4.5.0 ISO (staging)".
  3. In the live ISO press Ctrl+Alt+F2, log in as root, and run:
         sh /run/archiso/img_dev/delete-old-ubuntu.sh
  4. Reboot and boot the ISO again.
  5. In the installer choose /dev/mmcblk0 and then "Free space".
     Do not choose the full-disk mode: the ISO lives on p3.
  6. After Omarchy boots, restore the backup from p3 (see RESTORE.md).

p1 and p2 still exist. If anything looks wrong before step 3, the original
Ubuntu entry is still available from the staging GRUB menu.
EOF
