#!/usr/bin/env bash
set -euo pipefail
# Installeert alles: GNOME key setup + optioneel AC-freeze workaround.
# Gebruik:
#   ./install.sh
#   ./install.sh --with-ac-freeze-workaround

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/gnome-keys/install.sh" "$@"
