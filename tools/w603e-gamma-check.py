#!/usr/bin/env python3
"""Read-only RK3568 probe: compare DRM gamma requests with the VOP2 LUT cache.

Run as root on W603E with steady outputs. No modeset or DRM master required.
Only print aggregate statistics, not the contents of a suspect LUT.
"""
import ctypes as c
from pathlib import Path
import re
import sys

DRI_ROOT = Path('/sys/kernel/debug/dri')
DRM_MODE_OBJECT_CRTC = 0xcccccccc
DRM_CLIENT_CAP_ATOMIC = 3


class Properties(c.Structure):
    _fields_ = [('count', c.c_uint32), ('ids', c.POINTER(c.c_uint32)),
                ('values', c.POINTER(c.c_uint64))]


class Property(c.Structure):
    _fields_ = [('id', c.c_uint32), ('flags', c.c_uint32), ('name', c.c_char * 32)]


def crtc_properties(fd, crtc_id):
    drm = c.CDLL('libdrm.so.2', use_errno=True)
    drm.drmModeObjectGetProperties.restype = c.POINTER(Properties)
    drm.drmModeGetProperty.restype = c.POINTER(Property)
    if drm.drmSetClientCap(fd, DRM_CLIENT_CAP_ATOMIC, c.c_uint64(1)):
        raise OSError(c.get_errno(), 'drmSetClientCap')
    props = drm.drmModeObjectGetProperties(fd, crtc_id, c.c_uint32(DRM_MODE_OBJECT_CRTC))
    if not props:
        raise OSError(c.get_errno(), 'drmModeObjectGetProperties')
    values = {}
    try:
        for i in range(props.contents.count):
            prop = drm.drmModeGetProperty(fd, props.contents.ids[i])
            if not prop:
                raise OSError(c.get_errno(), 'drmModeGetProperty')
            try:
                values[prop.contents.name.decode()] = props.contents.values[i]
            finally:
                drm.drmModeFreeProperty(prop)
    finally:
        drm.drmModeFreeObjectProperties(props)
    return values


def lut_stats(words):
    # VOP2 packs B:G:R with log2(lut_len) bits per component.
    n = len(words)
    if n not in (256, 1024):
        raise ValueError(f'unexpected LUT length: {n}')
    channels = [[(w // n**k) % n for w in words] for k in range(3)]
    drops = [sum(a > b for a, b in zip(ch, ch[1:])) for ch in channels]
    return drops, [ch[-1] for ch in channels]


def main():
    # GPU-only DRM devices may register before the Rockchip display driver.
    cards = [p for p in DRI_ROOT.iterdir() if p.name.isdecimal()
             and (p / 'video_port0/gamma_lut').exists()]
    if len(cards) != 1:
        raise RuntimeError('expected one Rockchip VOP2 card; check debugfs and root access')
    dri = cards[0]
    state = (dri / 'state').read_text()
    regs = (dri / 'regs').read_text()
    # Each gamma_lut file lists all video ports. This is the driver's cache,
    # not a readback of the physical LUT SRAM. Check DSP_CTRL separately.
    dump = (dri / 'video_port0/gamma_lut').read_text()
    ports = re.findall(r'^crtc\[(\d+)\]: video_port(\d+)', state, re.M)
    if not ports:
        raise RuntimeError('no RK3568 CRTCs in debugfs')
    bad = False
    with open(f'/dev/dri/card{dri.name}', 'rb', buffering=0) as card:
        for crtc_id, vp in ports:
            p = crtc_properties(card.fileno(), int(crtc_id))
            if not p['ACTIVE']:
                print(f'VP{vp}: inactive')
                continue
            reg = 0xfe040c00 + 0x100 * int(vp)
            match = re.search(rf'^{reg:x}:\s+([0-9a-f]+)', regs, re.M)
            if not match:
                raise RuntimeError(f'VP{vp}: RK3568 DSP_CTRL not found')
            ctrl = int(match[1], 16)
            enabled = (ctrl >> 28) & 1
            blob = p.get('GAMMA_LUT', 0)
            print(f'VP{vp}: CRTC={crtc_id} GAMMA_LUT={blob} size={p.get("GAMMA_LUT_SIZE", 0)} '
                  f'DSP_CTRL={ctrl:#010x} lut_en={enabled}', end='')
            table = re.search(rf'Video port{vp} gamma:([\s\S]*?)(?=Video port|\Z)', dump)
            if enabled and table:
                words = [int(v, 16) for v in re.findall(r'0x[0-9a-f]+', table[1])]
                drops, white = lut_stats(words)
                print(f' drops_RGB={drops} white_RGB={white}', end='')
            elif enabled:
                print('  LUT cache unavailable', end='')
            if enabled and not blob:
                print('  WARNING: bypass requested but hardware LUT active', end='')
                bad = True
            elif blob and not enabled:
                print('  WARNING: LUT requested but hardware bypassed', end='')
                bad = True
            print()
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
