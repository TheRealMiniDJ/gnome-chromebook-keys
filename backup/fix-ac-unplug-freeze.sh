#!/bin/bash
set -euo pipefail
# Managed workaround for HP/ChromeOS EC AC-unplug freeze.
# DO NOT use revert automatically. This script only supports safe apply/status.
# It only unbinds GOOG0003:00 notify-acpi; charger GOOG0004:00 must remain active.

DEV="GOOG0003:00"
DRV="/sys/bus/platform/drivers/cros-usbpd-notify-acpi"
CHARGER="/sys/bus/platform/drivers/cros-usbpd-charger"
UNIT="/etc/systemd/system/fix-cros-usbpd-freeze.service"
RULE="/etc/udev/rules.d/99-cros-usbpd-no-notify.rules"
BIN="/usr/local/bin/fix-cros-usbpd-unbind.sh"

status() {
  echo "== gnome power =="
  gsettings list-recursively org.gnome.settings-daemon.plugins.power | grep -E 'sleep-inactive|power-saver' || true
  echo "== notify driver =="
  ls "$DRV" 2>&1 | head -20 || true
  echo "== charger driver =="
  ls "$CHARGER" 2>&1 | head -20 || true
  echo "== unit =="
  systemctl status fix-cros-usbpd-freeze.service --no-pager 2>&1 | head -20 || true
  echo "== files =="
  ls -l "$BIN" "$UNIT" "$RULE" 2>&1 || true
}

apply() {
  if [ "${EUID:-$(id -u)}" -ne 0 ]; then echo "run as root"; exit 1; fi
  install -D -m 0755 /usr/share/deminidj-opencode/scripts/fix-cros-usbpd-unbind.sh "$BIN"
  install -D -m 0644 /usr/share/deminidj-opencode/scripts/fix-cros-usbpd-freeze.service "$UNIT"
  install -D -m 0644 /usr/share/deminidj-opencode/scripts/99-cros-usbpd-no-notify.rules "$RULE"
  # Keep GNOME power safe
  if id -u deminidj >/dev/null 2>&1; then
    sudo -u deminidj DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u deminidj)/bus" \
      gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type 'nothing' || true
    sudo -u deminidj DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u deminidj)/bus" \
      gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-timeout 3600 || true
    sudo -u deminidj DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u deminidj)/bus" \
      gsettings set org.gnome.settings-daemon.plugins.power power-saver-profile-on-low-battery false || true
  fi
  systemctl daemon-reload
  systemctl enable --now fix-cros-usbpd-freeze.service || true
  udevadm control --reload-rules || true
  "$BIN" || true
  status
}

case "${1:-status}" in
  status) status ;;
  apply) apply ;;
  *) echo "usage: $0 [status|apply]"; exit 2 ;;
esac
