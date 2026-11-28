#!/usr/bin/env bash
set -euo pipefail

# Installeert de GNOME/Chromebook key-setup op een Ubuntu GNOME apparaat.
# Gebruik: ./install.sh [--with-ac-freeze-workaround]

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
APP_DIR="$HOME/.local/share/applications"
SYS_USER_DIR="$HOME/.config/systemd/user"
WITH_AC_FIX=0
for arg in "$@"; do
  case "$arg" in
    --with-ac-freeze-workaround) WITH_AC_FIX=1 ;;
    *) echo "Onbekende optie: $arg"; exit 2 ;;
  esac
done

need_cmd() { command -v "$1" >/dev/null 2>&1; }

echo "==> Controle pakketten"
MISSING=()
for pkg in ydotool brightnessctl python3-evdev; do
  if ! dpkg -s "$pkg" >/dev/null 2>&1; then MISSING+=("$pkg"); fi
done
if ((${#MISSING[@]})); then
  echo "Ontbrekende pakketten: ${MISSING[*]}"
  if need_cmd sudo; then
    echo "Installeren met sudo apt..."
    sudo apt update
    sudo apt install -y "${MISSING[@]}"
  else
    echo "Installeer handmatig: sudo apt install -y ${MISSING[*]}"
    exit 1
  fi
else
  echo "Pakketten al aanwezig."
fi

echo "==> Bestanden installeren"
mkdir -p "$BIN_DIR" "$APP_DIR" "$SYS_USER_DIR"
install -m 755 "$SCRIPT_DIR/bin/gnome-send-key" "$BIN_DIR/gnome-send-key"
install -m 755 "$SCRIPT_DIR/bin/gnome-fkeys.py" "$BIN_DIR/gnome-fkeys.py"
install -m 755 "$SCRIPT_DIR/bin/gnome-brightness-step" "$BIN_DIR/gnome-brightness-step"
install -m 755 "$SCRIPT_DIR/bin/open-emote.sh" "$BIN_DIR/open-emote.sh"
install -m 644 "$SCRIPT_DIR/applications/com.tomjwatson.Emote.desktop" "$APP_DIR/com.tomjwatson.Emote.desktop"
install -m 644 "$SCRIPT_DIR/systemd-user/gnome-fkeys.service" "$SYS_USER_DIR/gnome-fkeys.service"

echo "==> uinput permissies (voor F-key remap)"
if [ ! -e /dev/uinput ]; then
  echo "Waarschuwing: /dev/uinput bestaat niet."
else
  if need_cmd sudo; then
    sudo groupadd -f input || true
    sudo usermod -aG input "$USER" || true
    sudo tee /etc/udev/rules.d/90-uinput.rules >/dev/null <<'RULE'
KERNEL=="uinput", GROUP="input", MODE="0660", OPTIONS+="static_node=uinput"
RULE
    sudo udevadm control --reload-rules || true
    sudo udevadm trigger --name-match=uinput || true
  fi
fi

echo "==> GNOME instellingen toepassen"
# Belangrijk: geen werkruimte/dash-to-dock/Super+1..10 aanpassingen.

gsettings set org.gnome.desktop.wm.preferences mouse-button-modifier '<Super>'
gsettings set org.gnome.desktop.wm.keybindings cycle-group "@as []"
gsettings set org.gnome.desktop.wm.keybindings cycle-group-backward "@as []"
gsettings set org.gnome.desktop.wm.keybindings begin-move "@as []"
gsettings set org.gnome.desktop.wm.keybindings toggle-maximized "@as []"

gsettings set org.gnome.desktop.wm.keybindings toggle-fullscreen "['F13']"
gsettings set org.gnome.shell.keybindings show-screenshot-ui "['F14']"
gsettings set org.gnome.settings-daemon.plugins.media-keys volume-mute "['F15']"
gsettings set org.gnome.settings-daemon.plugins.media-keys volume-down "['F16']"
gsettings set org.gnome.settings-daemon.plugins.media-keys volume-up "['F17']"
gsettings set org.gnome.settings-daemon.plugins.media-keys help "['']"
gsettings set org.gnome.desktop.input-sources xkb-options "['shift:both_capslock']"
gsettings set org.freedesktop.ibus.panel.emoji hotkey "@as []" || true

# Custom shortcuts
SCHEMA="org.gnome.settings-daemon.plugins.media-keys"
SUB="org.gnome.settings-daemon.plugins.media-keys.custom-keybinding"
BASE="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings"

python3 - <<'PY'
import ast, subprocess, os
schema='org.gnome.settings-daemon.plugins.media-keys'
sub='org.gnome.settings-daemon.plugins.media-keys.custom-keybinding'
base='/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings'
home=os.path.expanduser('~')
wanted=[
  {'name':'Browser','command':'firefox','binding':'<Super>b'},
  {'name':'Bestanden','command':'nautilus','binding':'<Super>f'},
  {'name':'Terminal','command':'ptyxis','binding':'<Super>t'},
  {'name':'Delete','command':f'{home}/.local/bin/gnome-send-key Delete','binding':'<Super>BackSpace'},
  {'name':'Emote','command':f'{home}/.local/bin/open-emote.sh','binding':'<Super>period'},
]
cur=subprocess.check_output(['gsettings','get',schema,'custom-keybindings'],text=True).strip()
paths=[] if cur=='@as []' else ast.literal_eval(cur)
by_binding={}
for p in paths:
    b=subprocess.check_output(['gsettings','get',f'{sub}:{p}','binding'],text=True).strip().strip("'")
    by_binding[b]=p
used=set(paths)
def next_path():
    import re
    nums=[int(m.group(1)) for p in used for m in [re.search(r'custom(\d+)/$',p)] if m]
    n=(max(nums)+1) if nums else 0
    while True:
        p=f"{base}/custom{n}/"
        if p not in used: return p
        n+=1
for w in wanted:
    p=by_binding.get(w['binding']) or next_path()
    used.add(p)
    if p not in paths: paths.append(p)
    for k in ['name','command','binding']:
        subprocess.check_call(['gsettings','set',f'{sub}:{p}',k,w[k]])
subprocess.check_call(['gsettings','set',schema,'custom-keybindings',str(paths)])
print('custom keybindings ok')
PY

echo "==> systemd user service"
systemctl --user daemon-reload
systemctl --user enable --now gnome-fkeys.service

if [ "$WITH_AC_FIX" -eq 1 ]; then
  echo "==> AC freeze workaround (optioneel, vereist sudo)"
  if [ -x "$SCRIPT_DIR/../ac-freeze-workaround/install.sh" ]; then
    sudo "$SCRIPT_DIR/../ac-freeze-workaround/install.sh"
  else
    echo "ac-freeze-workaround/install.sh niet gevonden"
  fi
fi

echo
echo "Klaar."
echo "- Log uit/in als F-keys/Super nog niet goed werken (nodig voor input-groep/uinput)."
echo "- Test: F1-F10 acties, Super+F1..F12 echte F-toetsen, Alt+F6/F7, Alt+F9/F10, Super+."
echo "- Optioneel: ./install.sh --with-ac-freeze-workaround (alleen bij bekende GOOG0003:00 AC-unplug freeze)."
