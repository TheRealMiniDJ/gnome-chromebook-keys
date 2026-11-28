#!/usr/bin/env python3
import os, subprocess, threading, signal, sys, time, re
from evdev import InputDevice, UInput, ecodes, list_devices

def log(*a):
    pass

BRIGHT_STEP = os.path.expanduser('~/.local/bin/gnome-brightness-step')

# Keys we care about
FKEYS = {ecodes.KEY_F1, ecodes.KEY_F2, ecodes.KEY_F3, ecodes.KEY_F4, ecodes.KEY_F5,
         ecodes.KEY_F6, ecodes.KEY_F7, ecodes.KEY_F8, ecodes.KEY_F9, ecodes.KEY_F10,
         ecodes.KEY_F11, ecodes.KEY_F12}
MODS = {ecodes.KEY_LEFTALT, ecodes.KEY_RIGHTALT, ecodes.KEY_LEFTMETA, ecodes.KEY_RIGHTMETA,
        ecodes.KEY_LEFTCTRL, ecodes.KEY_RIGHTCTRL, ecodes.KEY_LEFTSHIFT, ecodes.KEY_RIGHTSHIFT}

REPEAT_DELAY = 0.35
REPEAT_INTERVAL = 0.05

class Hold:
    def __init__(self, fn):
        self.fn = fn
        self.pressed = False
        self.stop = threading.Event()
        self.thread = None
    def start(self, fire_now=True):
        if self.pressed: return
        self.pressed = True
        self.stop.clear()
        if fire_now:
            self.fn()
        self.thread = threading.Thread(target=self._loop, daemon=True)
        self.thread.start()
    def _loop(self):
        if self.stop.wait(REPEAT_DELAY): return
        while not self.stop.is_set():
            self.fn()
            if self.stop.wait(REPEAT_INTERVAL): return
    def stop_hold(self):
        self.pressed = False
        self.stop.set()

dev = None
ui = None
alt = False
meta_phys = set()      # physically held meta keys
meta_pending = set()   # meta keys suppressed, not forwarded to GNOME
meta_forwarded = set() # meta keys forwarded to GNOME
meta_used = False      # a Super+F* combo consumed during this hold
vol_active = None      # KEY_F9 or KEY_F10 while held
vol_held = []          # ordered physically held volume keys
vol_hold = None
_fkey_restore_timer = None
_fkey_restore_conflicts = []

def emit(code, value):
    ui.write(ecodes.EV_KEY, code, value)
    ui.syn()

def tap(code):
    emit(code, 1); emit(code, 0)

def combo(*codes):
    for c in codes: emit(c, 1)
    for c in reversed(codes): emit(c, 0)

def run_bg(cmd):
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


_last_vol_sound = 0.0
_VOL_SOUND_MIN_INTERVAL = 0.08  # throttle to avoid lag/process pileup

def play_ubuntu_volume_sound():
    global _last_vol_sound
    now = time.monotonic()
    if now - _last_vol_sound < _VOL_SOUND_MIN_INTERVAL:
        return
    _last_vol_sound = now
    subprocess.Popen(['canberra-gtk-play', '-i', 'audio-volume-change'],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def get_volume():
    try:
        out = subprocess.check_output(['wpctl', 'get-volume', '@DEFAULT_AUDIO_SINK@'],
                                      text=True, stderr=subprocess.DEVNULL).strip()
        m = re.search(r'Volume:\s*([0-9.]+)', out)
        return float(m.group(1)) if m else None
    except Exception:
        return None

holds = {
    ecodes.KEY_F6: Hold(lambda: tap(ecodes.KEY_BRIGHTNESSDOWN)),
    ecodes.KEY_F7: Hold(lambda: tap(ecodes.KEY_BRIGHTNESSUP)),
}

def vol_tap(code):
    tap(ecodes.KEY_VOLUMEDOWN if code == ecodes.KEY_F9 else ecodes.KEY_VOLUMEUP)

def vol_ensure_hold():
    global vol_hold
    if vol_hold is None:
        vol_hold = Hold(lambda: vol_tap(vol_active) if vol_active in (ecodes.KEY_F9, ecodes.KEY_F10) else None)

def vol_press(code):
    global vol_active
    if code not in vol_held:
        vol_held.append(code)
    vol_active = code
    vol_tap(code)
    play_ubuntu_volume_sound()
    vol_ensure_hold()
    if vol_hold.pressed:
        vol_hold.stop_hold()
    vol_hold.start(fire_now=False)

def vol_release(code):
    global vol_active
    if code in vol_held:
        vol_held.remove(code)
    if vol_active == code:
        vol_active = vol_held[-1] if vol_held else None
    if vol_active is None and vol_hold and vol_hold.pressed:
        vol_hold.stop_hold()

def cleanup(*_):
    global dev, ui
    try:
        if dev: dev.ungrab()
    except Exception:
        pass
    try:
        if ui: ui.close()
    except Exception:
        pass
    sys.exit(0)

def handle_fkey(code, value):
    global alt
    # Super+F* => real F* without triggering Super tap/overview
    if (meta_phys or meta_pending or meta_forwarded) and not alt:
        global meta_used
        if value in (1, 2):
            meta_used = True
            # Temporarily clear conflicting GNOME bindings so real F-key reaches app
            conflicts = []
            if code == ecodes.KEY_F4:
                conflicts.append(('org.gnome.desktop.wm.keybindings','toggle-fullscreen','[\"F4\"]'))
            elif code == ecodes.KEY_F5:
                conflicts.append(('org.gnome.shell.keybindings','show-screenshot-ui','[\"F5\"]'))
            elif code == ecodes.KEY_F8:
                conflicts.append(('org.gnome.settings-daemon.plugins.media-keys','volume-mute','[\"F8\"]'))
            elif code == ecodes.KEY_F9:
                conflicts.append(('org.gnome.settings-daemon.plugins.media-keys','volume-down','[\"F9\"]'))
            elif code == ecodes.KEY_F10:
                conflicts.append(('org.gnome.settings-daemon.plugins.media-keys','volume-up','[\"F10\"]'))
            if conflicts:
                global _fkey_restore_timer, _fkey_restore_conflicts
                # cancel pending restore and merge conflicts
                if _fkey_restore_timer is not None:
                    _fkey_restore_timer.cancel()
                # keep newest value for each (schema,key)
                merged = { (s,k):v for s,k,v in _fkey_restore_conflicts }
                for s,k,v in conflicts:
                    merged[(s,k)] = v
                _fkey_restore_conflicts = [(s,k,v) for (s,k),v in merged.items()]

                def _send_and_schedule_restore():
                    global _fkey_restore_timer, _fkey_restore_conflicts
                    for schema,key,_ in list(merged.keys()):
                        pass
                    for schema,key,_ in conflicts:
                        subprocess.run(['gsettings','set',schema,key,'[]'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    time.sleep(0.15)
                    try:
                        ui.write(ecodes.EV_KEY, code, 1); ui.syn()
                        time.sleep(0.03)
                        ui.write(ecodes.EV_KEY, code, 0); ui.syn()
                    except Exception:
                        pass
                    def _restore():
                        global _fkey_restore_timer, _fkey_restore_conflicts
                        for schema,key,val in _fkey_restore_conflicts:
                            subprocess.run(['gsettings','set',schema,key,val], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        _fkey_restore_conflicts = []
                        _fkey_restore_timer = None
                    _fkey_restore_timer = threading.Timer(1.5, _restore)
                    _fkey_restore_timer.daemon = True
                    _fkey_restore_timer.start()
                threading.Thread(target=_send_and_schedule_restore, daemon=True).start()
            else:
                tap(code)
        return True

    # Alt+F6/F7 fine brightness, no hold
    if alt and not (meta_phys or meta_pending or meta_forwarded) and code == ecodes.KEY_F6:
        if value == 1: run_bg([BRIGHT_STEP, 'down', '1'])
        return True
    if alt and not (meta_phys or meta_pending or meta_forwarded) and code == ecodes.KEY_F7:
        if value == 1: run_bg([BRIGHT_STEP, 'up', '1'])
        return True
    # Alt+F9/F10 fine volume hold via native keys (release Alt virtually)
    if alt and not (meta_phys or meta_pending or meta_forwarded) and code in (ecodes.KEY_F9, ecodes.KEY_F10):
        if value == 1:
            emit(ecodes.KEY_LEFTALT, 0); emit(ecodes.KEY_RIGHTALT, 0)
            vol_press(code)
        elif value == 0:
            vol_release(code)
            if alt:
                emit(ecodes.KEY_LEFTALT, 1)
        return True

    if alt or meta_phys or meta_pending or meta_forwarded:
        return False  # forward unknown Alt/Meta+F combos

    # Plain F1-F10 actions
    if code == ecodes.KEY_F1:
        if value in (1,2): combo(ecodes.KEY_LEFTALT, ecodes.KEY_LEFT)
        return True
    if code == ecodes.KEY_F2:
        if value in (1,2): combo(ecodes.KEY_LEFTALT, ecodes.KEY_RIGHT)
        return True
    if code == ecodes.KEY_F3:
        if value in (1,2): combo(ecodes.KEY_LEFTCTRL, ecodes.KEY_R)
        return True
    if code == ecodes.KEY_F4:
        if value in (1,2): tap(ecodes.KEY_F4)  # bound in GNOME
        return True
    if code == ecodes.KEY_F5:
        if value in (1,2): tap(ecodes.KEY_F5)  # GNOME screenshot
        return True
    if code == ecodes.KEY_F6:
        if value == 1: holds[code].start()
        elif value == 0: holds[code].stop_hold()
        return True
    if code == ecodes.KEY_F7:
        if value == 1: holds[code].start()
        elif value == 0: holds[code].stop_hold()
        return True
    if code == ecodes.KEY_F8:
        if value == 1:
            tap(ecodes.KEY_MUTE)
            play_ubuntu_volume_sound()
        return True
    if code in (ecodes.KEY_F9, ecodes.KEY_F10):
        if value == 1:
            vol_press(code)
        elif value == 0:
            vol_release(code)
        # ignore value==2 (autorepeat) - we use internal timer
        return True
    return False

def find_keyboard():
    candidates = []
    for path in list_devices():
        try:
            d = InputDevice(path)
        except Exception:
            continue
        name = (d.name or '').lower()
        caps = d.capabilities().get(ecodes.EV_KEY, [])
        if not caps:
            continue
        # skip our own virtual/uinput devices
        if 'gnome-fkeys' in name or 'ydotool' in name or 'virtual' in name:
            continue
        has_fkeys = all(k in caps for k in [ecodes.KEY_F1, ecodes.KEY_F6, ecodes.KEY_F10])
        if not has_fkeys:
            continue
        score = 0
        if 'at translated set 2 keyboard' in name: score += 100
        if 'keyboard' in name: score += 20
        if 'internal' in name: score += 10
        if 'spi' in (d.phys or '').lower(): score += 5
        candidates.append((score, path, d.name))
    if not candidates:
        return None
    candidates.sort(reverse=True)
    return candidates[0][1]

def main():
    global dev, ui, alt, meta_phys, meta_pending, meta_forwarded, meta_used, vol_active
    signal.signal(signal.SIGTERM, cleanup)
    signal.signal(signal.SIGINT, cleanup)
    while True:
        try:
            alt = False
            meta_phys.clear(); meta_pending.clear(); meta_forwarded.clear()
            meta_used = False
            vol_active = None
            vol_held.clear()
            if vol_hold and vol_hold.pressed:
                vol_hold.stop_hold()
            for h in holds.values():
                h.stop_hold()
            devpath = find_keyboard()
            if not devpath:
                time.sleep(2)
                continue
            dev = InputDevice(devpath)
            caps = dev.capabilities()
            keys = set(caps.get(ecodes.EV_KEY, []))
            for k in [ecodes.KEY_BRIGHTNESSDOWN, ecodes.KEY_BRIGHTNESSUP, ecodes.KEY_VOLUMEDOWN, ecodes.KEY_VOLUMEUP, ecodes.KEY_MUTE,
                      ecodes.KEY_LEFT, ecodes.KEY_RIGHT, ecodes.KEY_LEFTCTRL, ecodes.KEY_R,
                      ecodes.KEY_F1,ecodes.KEY_F2,ecodes.KEY_F3,ecodes.KEY_F4,ecodes.KEY_F5,ecodes.KEY_F6,ecodes.KEY_F7,ecodes.KEY_F8,ecodes.KEY_F9,ecodes.KEY_F10,ecodes.KEY_F11,ecodes.KEY_F12]:
                keys.add(k)
            ui = UInput({ecodes.EV_KEY: list(keys)}, name='gnome-fkeys-virtual')
            dev.grab()
            for ev in dev.read_loop():
                if ev.type != ecodes.EV_KEY:
                    ui.write_event(ev); ui.syn(); continue
                if ev.code in (ecodes.KEY_LEFTALT, ecodes.KEY_RIGHTALT):
                    alt = ev.value in (1, 2)
                    ui.write_event(ev); ui.syn(); continue
                if ev.code in (ecodes.KEY_LEFTMETA, ecodes.KEY_RIGHTMETA):
                    if ev.value == 1:
                        meta_phys.add(ev.code)
                        if ev.code not in meta_forwarded:
                            meta_pending.add(ev.code)
                            meta_used = False
                        log('meta down', ev.code, 'phys', meta_phys, 'pend', meta_pending)
                    elif ev.value == 2:
                        pass
                    elif ev.value == 0:
                        meta_phys.discard(ev.code)
                        if ev.code in meta_pending:
                            meta_pending.discard(ev.code)
                            log('meta up pending', ev.code, 'used', meta_used, 'phys', meta_phys)
                            if not meta_used:
                                tap(ev.code)
                        elif ev.code in meta_forwarded:
                            meta_forwarded.discard(ev.code)
                            log('meta up forwarded', ev.code)
                            ui.write_event(ev); ui.syn()
                        else:
                            log('meta up other', ev.code)
                            ui.write_event(ev); ui.syn()
                    continue
                if ev.code in FKEYS:
                    if not handle_fkey(ev.code, ev.value):
                        # Not handled as our remap; flush pending meta only on real press
                        if meta_pending and ev.value == 1 and ev.code not in MODS:
                            for mc in list(meta_pending):
                                emit(mc, 1)
                                meta_forwarded.add(mc)
                            meta_pending.clear()
                        ui.write_event(ev); ui.syn()
                    continue
                # For non-F keys, do not flush pending Super for key-repeat noise;
                # only flush on a real different key press so Super+<key> works.
                if meta_pending and ev.value == 1 and ev.code not in MODS:
                    for mc in list(meta_pending):
                        emit(mc, 1)
                        meta_forwarded.add(mc)
                    meta_pending.clear()
                ui.write_event(ev); ui.syn()
        except OSError:
            pass
        except Exception:
            pass
        finally:
            try:
                if dev: dev.ungrab()
            except Exception:
                pass
            try:
                if ui: ui.close()
            except Exception:
                pass
            dev = None
            ui = None
        time.sleep(1)

if __name__ == '__main__':
    main()
