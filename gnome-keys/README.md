# GNOME Chromebook key setup

Installeert de aangepaste toetsen voor Ubuntu GNOME op Chromebooks.

## Wat het instelt

- **Normale F-toetsen (zonder Super):**
  - `F1` = terug (`Alt+Left`)
  - `F2` = verder (`Alt+Right`)
  - `F3` = vernieuwen (`Ctrl+R`)
  - `F4` = fullscreen (GNOME)
  - `F5` = screenshot UI (GNOME)
  - `F6/F7` = helderheid omlaag/omhoog (hold, officiële OSD via brightness keys)
  - `F8` = mute
  - `F9/F10` = volume omlaag/omhoog
- **Super+F1..F12** = echte `F1..F12`
- **Alt+F6/F7** = helderheid ±1% (fijn)
- **Alt+F9/F10** = fijne volume-hold (officiële OSD)
- **Sneltoetsen:** `Super+B` Browser, `Super+F` Bestanden, `Super+T` Terminal, `Super+Backspace` Delete, `Super+.` Emote
- **Input:** beide Shifts = Caps Lock; IBus emoji-hotkey uit (`Super+.` kan Emote zijn)
- **WM-conflicten opgelost:** `cycle-group`, `cycle-group-backward`, `begin-move`, `toggle-maximized` op leeg gezet; `mouse-button-modifier` op `<Super>`
- **Geen aanpassingen aan:** werkruimtes, dash-to-dock, `Super+1..10` app-hotkeys

## Installeren op een ander apparaat

```bash
git clone https://github.com/TheRealMiniDJ/gnome-chromebook-keys.git
cd gnome-chromebook-keys/gnome-keys
./install.sh
```

Als `./install.sh` niet uitvoerbaar is:

```bash
chmod +x install.sh
./install.sh
```

## Na installatie

- **Log uit/in** als F-keys/Super+F niet direct werken (nodig voor `input` groep / `uinput`).
- Test: `F1-F10`, `Super+F1..F12`, `Alt+F6/F7`, `Alt+F9/F10`, `Super+.`
- Emote optioneel: `flatpak install flathub com.tomjwatson.Emote`

## Optionele AC-freeze workaround

Alleen voor bekende Chromebook/HP EC gevallen met `GOOG0003:00` AC-unplug freeze:

```bash
cd gnome-chromebook-keys/gnome-keys
./install.sh --with-ac-freeze-workaround
```

Dit raakt **alleen** `GOOG0003:00` notify-acpi aan, niet de charger. Zie `../ac-freeze-workaround/README.md`.

## Bestanden

- `bin/gnome-fkeys.py` - evdev/uinput F-key remapper (user service)
- `bin/gnome-send-key` - ydotool key sender
- `bin/gnome-brightness-step` - helderheidstappen
- `bin/open-emote.sh` - Emote openen/activeren
- `systemd-user/gnome-fkeys.service` - systemd user service
- `applications/com.tomjwatson.Emote.desktop` - lokale Emote launcher override (NoDisplay)
- `install.sh` - installer
