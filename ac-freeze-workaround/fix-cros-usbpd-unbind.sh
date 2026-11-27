#!/bin/bash
set -euo pipefail
DEV="GOOG0003:00"
DRV="/sys/bus/platform/drivers/cros-usbpd-notify-acpi"
CHARGER="/sys/bus/platform/drivers/cros-usbpd-charger"
LOGTAG="fix-cros-usbpd-freeze"

log() { logger -t "$LOGTAG" -- "$*"; echo "$LOGTAG: $*"; }

# Never touch charger driver/device; only unbind notify-acpi device if present.
if [ -e "$DRV/$DEV" ]; then
  echo "$DEV" > "$DRV/unbind" || true
  log "unbound $DEV from cros-usbpd-notify-acpi"
else
  log "$DEV not bound to cros-usbpd-notify-acpi"
fi

# Ensure charger remains active
if [ -d "$CHARGER" ]; then
  log "charger driver present"
else
  log "charger driver missing"
fi
