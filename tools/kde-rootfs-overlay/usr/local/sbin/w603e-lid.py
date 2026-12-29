#!/usr/bin/python3
import os, glob, struct, subprocess, time

ENV = ['XDG_RUNTIME_DIR=/run/user/1000', 'WAYLAND_DISPLAY=wayland-0',
       'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus']

def find_lid():
    for p in glob.glob('/sys/class/input/input*/name'):
        try:
            if open(p).read().strip() == 'Lid Switch':
                base = os.path.dirname(p)
                evs = glob.glob(base + '/event*')
                if evs:
                    return '/dev/input/' + os.path.basename(evs[0])
        except Exception:
            pass
    return None

def kscreen(*args):
    try:
        subprocess.run(['runuser', '-u', 'w603e', '--', 'env'] + ENV +
                       ['/usr/bin/kscreen-doctor'] + list(args),
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
    except Exception:
        pass

def on_lid(closed):
    if closed:
        kscreen('output.eDP-1.disable')
    else:
        kscreen('output.eDP-1.enable', 'output.eDP-1.mode.1920x1200@60',
                'output.eDP-1.position.0,0')

dev = None
while True:
    if not dev or not os.path.exists(dev):
        dev = find_lid()
        if not dev:
            time.sleep(2)
            continue
    try:
        fd = os.open(dev, os.O_RDONLY)
        while True:
            data = os.read(fd, 24 * 64)
            if not data:
                break
            for i in range(0, len(data) - 23, 24):
                _sec, _usec, typ, code, val = struct.unpack_from('qqHHi', data, i)
                if typ == 5 and code == 0:  # EV_SW, SW_LID
                    on_lid(val != 0)
    except Exception:
        time.sleep(1)
    finally:
        try:
            os.close(fd)
        except Exception:
            pass
