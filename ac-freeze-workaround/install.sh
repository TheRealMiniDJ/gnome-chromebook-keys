#!/usr/bin/env bash
set -euo pipefail
# Installeert de veilige AC-unplug freeze workaround voor GOOG0003:00 notify-acpi.
# Raakt GOOG0004:00 charger NIET aan. Geen revert.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [ "${EUID:-$(id -u)}" -ne 0 ]; then
  echo "Voer uit met sudo: sudo ./install.sh"
  exit 1
fi

install -D -m 0755 "$SCRIPT_DIR/fix-cros-usbpd-unbind.sh" /usr/local/bin/fix-cros-usbpd-unbind.sh
install -D -m 0644 "$SCRIPT_DIR/fix-cros-usbpd-freeze.service" /etc/systemd/system/fix-cros-usbpd-freeze.service
install -D -m 0644 "$SCRIPT_DIR/99-cros-usbpd-no-notify.rules" /etc/udev/rules.d/99-cros-usbpd-no-notify.rules
install -D -m 0755 "$SCRIPT_DIR/fix-ac-unplug-freeze.sh" /usr/share/deminidj-opencode/scripts/fix-ac-unplug-freeze.sh

# Also keep local copies in expected location for status script
mkdir -p /usr/share/deminidj-opencode/scripts
cp "$SCRIPT_DIR/fix-cros-usbpd-unbind.sh" /usr/share/deminidj-opencode/scripts/
cp "$SCRIPT_DIR/fix-cros-usbpd-freeze.service" /usr/share/deminidj-opencode/scripts/
cp "$SCRIPT_DIR/99-cros-usbpd-no-notify.rules" /usr/share/deminidj-opencode/scripts/

# Safe GNOME power settings
if id -u deminidj >/dev/null 2>&1; then
  TARGET_USER=deminidj
else
  TARGET_USER="${SUDO_USER:-}"
fi
if [ -n "$TARGET_USER" ]; then
  UID_T=$(id -u "$TARGET_USER")
  sudo -u "$TARGET_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_T/bus" \
    gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type 'nothing' || true
  sudo -u "$TARGET_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_T/bus" \
    gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-timeout 3600 || true
  sudo -u "$TARGET_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_T/bus" \
    gsettings set org.gnome.settings-daemon.plugins.power power-saver-profile-on-low-battery false || true
fi

systemctl daemon-reload
systemctl enable --now fix-cros-usbpd-freeze.service
udevadm control --reload-rules || true
/usr/local/bin/fix-cros-usbpd-unbind.sh || true

echo "Geïnstalleerd. Status:"
systemctl status fix-cros-usbpd-freeze.service --no-pager | head -20 || true
ls /sys/bus/platform/drivers/cros-usbpd-notify-acpi 2>&1 | head -20 || true
