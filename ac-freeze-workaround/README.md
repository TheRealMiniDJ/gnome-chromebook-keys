# AC-unplug freeze workaround (Chromebook/ChromeOS EC)

Veilige workaround voor HP/Chromebook-platforms waar `GOOG0003:00` (cros-usbpd-notify-acpi) een freeze kan veroorzaken bij AC uit.

## Wat het doet

- Unbindt **alleen** `GOOG0003:00` van `cros-usbpd-notify-acpi`
- Raakt **niet** `GOOG0004:00`/charger aan
- Installeert systemd service + udev rule
- Zet veilige GNOME power-instellingen

## Installeren

```bash
cd ac-freeze-workaround
sudo ./install.sh
```

## Controleren

```bash
systemctl status fix-cros-usbpd-freeze.service --no-pager
ls /sys/bus/platform/drivers/cros-usbpd-notify-acpi
```

`GOOG0003:00` mag niet gebonden zijn; charger moet aanwezig blijven.
