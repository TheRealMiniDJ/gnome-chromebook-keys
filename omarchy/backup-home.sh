#!/usr/bin/env bash
# Make a clean, restorable archive of the personal files and configuration
# that matter after the Ubuntu install is wiped.
#
# It deliberately skips things that are large and reproducible: Snap and
# Flatpak application payloads, GNOME Boxes VM images, Minecraft assets and
# libraries, package caches, thumbnails, and downloaded ISOs.
#
# Run as the normal desktop user (not root):
#   ./omarchy/backup-home.sh
set -euo pipefail

HOME_DIR="${HOME:-/home/deminidj}"
STAMP=$(date +%Y%m%d-%H%M%S)
OUT="${1:-$HOME_DIR/omarchy-backup-$STAMP.tar.zst}"
LIST=$(mktemp)
trap 'rm -f "$LIST"' EXIT

if [[ -e $OUT ]]; then
  echo "Refusing to overwrite existing archive: $OUT" >&2
  exit 1
fi

cat >"$LIST" <<'EOF'
Documenten
Afbeeldingen
Bureaublad
Video's
Muziek
Projecten
Openbaar
Sjablonen
chromebook-linux-audio
.bash_history
.gitconfig
.gnupg
.ssh
.config
.local/share/net.millida.launcher/minecraft/profiles
snap/firefox/common/.mozilla
snap/thunderbird/common
.var/app/com.tomjwatson.Emote
gnome-keybindings-backup.txt
EOF

# Keep the archive readable only by the owner, since it can contain keys and
# browser data.
umask 077

echo "==> Writing $OUT"
tar --create --file - \
  --directory "$HOME_DIR" \
  --exclude='.config/ai.opencode.desktop' \
  --exclude='.config/*/Cache' \
  --exclude='.config/*/cache' \
  --exclude='.config/*/Code Cache' \
  --exclude='.config/*/GPUCache' \
  --exclude='.config/*/GPUPersistentCache' \
  --exclude='.config/*/Partitions' \
  --exclude='.config/*/compile-cache' \
  --exclude='.mozilla/firefox/*/cache2' \
  --exclude='.mozilla/firefox/*/startupCache' \
  --exclude='.mozilla/firefox/*/shader-cache' \
  --exclude='.mozilla/firefox/*/storage/permanent' \
  --exclude='*.sock' \
  --exclude='*.lock' \
  --exclude='*/cache/*' \
  --exclude='*/Cache/*' \
  --warning=no-file-changed \
  --ignore-failed-read \
  --files-from "$LIST" \
  | zstd -T0 -12 -o "$OUT"

echo "==> Verifying the compressed stream"
zstd -t "$OUT"

echo "==> Listing the archive"
tar --list --file "$OUT" >"${OUT}.list"
wc -l "${OUT}.list"

echo "==> Archive size"
du -h "$OUT"
echo "Done: $OUT"
