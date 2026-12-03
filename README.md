# GNOME Chromebook keys / fixes

Repo met mijn Chromebook+Ubuntu GNOME setup.

## Opdracht voor OpenCode / Omarchy-migratie

Zie [`CHROMEBOOK-ALLES.txt`](CHROMEBOOK-ALLES.txt) voor de opdracht:
het eindresultaat, de randvoorwaarden, de controles, de sneltoetsen, de
AC-freeze workaround, de backup en de Hyprland-aantekeningen.

## Snel installeren (alles)

```bash
git clone https://github.com/TheRealMiniDJ/gnome-chromebook-keys.git
cd gnome-chromebook-keys
./install.sh
```

## Alles + AC-freeze workaround

```bash
git clone https://github.com/TheRealMiniDJ/gnome-chromebook-keys.git
cd gnome-chromebook-keys
./freeze
```

`./freeze` is hetzelfde als `./install.sh --with-ac-freeze-workaround` (alleen gebruiken bij bekende `GOOG0003:00` AC-unplug freeze).

## Wat zit erin

- `gnome-keys/` - F-keys, Super+F echte F-toetsen, Alt helderheid/volume, sneltoetsen, Emote launcher, Caps Lock via beide Shifts.
- `ac-freeze-workaround/` - optionele veilige workaround voor `GOOG0003:00` AC-unplug freeze (raakt charger niet aan).

Zie `gnome-keys/README.md` en `ac-freeze-workaround/README.md`.
