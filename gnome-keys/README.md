# GNOME Chromebook key setup

Installeert de aangepaste toetsen voor Ubuntu GNOME op Chromebooks.

## Wat het instelt

- `F1` terug, `F2` verder, `F3` vernieuwen
- `F4` fullscreen, `F5` screenshot
- `F6/F7` helderheid (hold)
- `F8` mute, `F9/F10` volume
- `Super+F1..F12` = echte `F1..F12`
- `Alt+F6/F7` = helderheid ±1%
- `Alt+F9/F10` = fijne volume-hold
- `Super+B` Browser, `Super+F` Bestanden, `Super+T` Terminal
- `Super+Backspace` = Delete
- `Super+.` = Emote (vereist Emote flatpak)
- Beide Shifts = Caps Lock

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

- Log uit/in als F-keys niet direct werken (voor `input` groep / `uinput`).
- Emote is optioneel; installeer met: `flatpak install flathub com.tomjwatson.Emote`

## Bestanden

- `bin/gnome-fkeys.py` - evdev/uinput F-key remapper
- `bin/gnome-send-key` - ydotool key sender
- `bin/gnome-brightness-step` - helderheidstappen
- `bin/open-emote.sh` - Emote openen/activeren
- `systemd-user/gnome-fkeys.service` - user service
- `install.sh` - installer
