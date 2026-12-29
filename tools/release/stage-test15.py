#!/usr/bin/env python3
"""Stage a validated SC8886 FIT (#15 or Mesa #16) and its own resource partition, never the #14 DTB."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile

if not __debug__:
    raise RuntimeError('Run without -O')
here = Path(__file__).resolve().parent
project = here.parents[1]
pack = Path(sys.argv[1]).resolve(strict=True)
profile = sys.argv[2] if len(sys.argv) == 3 else 'test15'
assert profile in ('test15', 'test15-smb', 'mesa16')
mesa = profile == 'mesa16'
source = Path('/root/work/w603e-mesa16/fit/boot.img') if mesa else project / 'out/boot_rk612_kde_sc8886_test15.img'
manifest = 'mesa16.sha256' if mesa else 'test15.sha256'
expected = {name: digest for digest, name in (row.split() for row in (here / manifest).read_text().splitlines())}


def get(file, node, prop, fmt='u'):
    return subprocess.check_output(['fdtget', '-t', fmt, file, node, prop], text=True).strip()


fit = source.read_bytes()
assert hashlib.sha256(fit).hexdigest() == expected['boot.img']
assert len(fit) == int(get(source, '/', 'totalsize')) <= 128 * 1024**2
assert get(source, '/configurations', 'default', 's') == 'conf'
assert int(get(source, '/images/kernel', 'entry')) == int(get(source, '/images/kernel', 'load')) == 0xc00000
assert int(get(source, '/images/fdt', 'load')) == 0xa100000
assert int(get(source, '/images/ramdisk', 'load')) == 0xa200000
parts = {}
end = 0x800
for name in ('fdt', 'kernel', 'resource', 'ramdisk'):
    ref = 'multi' if name == 'resource' else name
    assert get(source, '/configurations/conf', ref, 's') == name
    node = '/images/' + name
    pos = int(get(source, node, 'data-position'))
    size = int(get(source, node, 'data-size'))
    assert pos >= end and pos % 512 == 0 and size > 0 and pos + size <= len(fit)
    end = pos + size
    data = fit[pos:end]
    assert get(source, node + '/hash', 'algo', 's') == 'sha256'
    assert hashlib.sha256(data).digest() == bytes(map(int, get(source, node + '/hash', 'value', 'bu').split()))
    parts[name] = data
    print(name, size, hashlib.sha256(data).hexdigest())
assert parts['ramdisk'] == (project / 'out/boot_initramfs_rk612.cpio').read_bytes()
assert parts['resource'].count(parts['fdt']) == 1
assert hashlib.sha256(parts['resource']).hexdigest() == expected['resource.img']
version = b'#16 SMP Tue Dec 29 02:56:00 CST 2026' if mesa else b'#15 SMP Tue Dec 29 01:19:52 CST 2026'
assert version in parts['kernel'] and b'W603E V2 SC8886 0x6601: ACOK/SBS policy' in parts['kernel']
helper = (here.parent / 'kde-rootfs-overlay/usr/local/sbin/w603e-usb-host').read_bytes()
assert version in helper and b'zte,w603e-v2-sc8886' in helper
with tempfile.TemporaryDirectory() as tmp:
    dtb = Path(tmp) / 'rk-kernel.dtb'
    dtb.write_bytes(parts['fdt'])
    charger = '/i2c@fdd40000/charger@6b'
    assert get(dtb, charger, 'compatible', 's') == 'zte,w603e-v2-sc8886'
    assert get(dtb, charger, 'board-version') == '2'
    assert get(dtb, '/i2c@fdd40000/smart_battery@0b', 'power-supplies') == get(dtb, charger, 'phandle')
    assert get(dtb, '/rockchip-suspend', 'rockchip,sleep-mode-config', 'x') == '4c4'
    assert get(dtb, '/rockchip-suspend', 'rockchip,wakeup-config', 'x') == '10'
    if mesa:
        import zlib
        kernel = parts['kernel']
        start = kernel.index(b'IKCFG_ST' + bytes([31, 139])) + 8
        config = zlib.decompress(kernel[start:], wbits=31)
        assert config == (source.parents[1] / 'build/.config').read_bytes()
        lines = set(config.decode().splitlines())
        for opt in ('DRM_PANFROST=y', 'DRM_ROCKCHIP=y', 'ROCKCHIP_VOP2=y', 'ROCKCHIP_MPP_SERVICE=y',
                    'CIFS=m', 'NETFS_SUPPORT=m', 'CIFS_UPCALL=y', 'CIFS_DFS_UPCALL=y', 'CIFS_XATTR=y',
                    'BT_MTKSDIO=m', 'MT7663S=m', 'SND_SOC_ROCKCHIP_MULTICODECS=y'):
            assert 'CONFIG_' + opt in lines, opt
        for opt in ('MALI400', 'MALI_MIDGARD', 'MALI_BIFROST', 'MALI_VALHALL', 'DRM_IGNORE_IOTCL_PERMIT',
                    'CIFS_ALLOW_INSECURE_LEGACY', 'SMB_SERVER'):
            assert '# CONFIG_' + opt + ' is not set' in lines, opt
        assert b'Headset bias requires jack GPIO and dedicated ADC' in kernel
        assert hashlib.sha256(kernel).hexdigest() == '13a69cf3fe731f0efbda778fde83ea8b5bb7e9e4051123108a1c2286cbf25391'
        built_image = source.parents[1] / 'build/arch/arm64/boot/Image'
        if built_image.exists():
            assert kernel == built_image.read_bytes()
        assert parts['fdt'] == source.with_name('rk-kernel.dtb').read_bytes()
        gpu = '/gpu@fde60000'
        assert get(dtb, gpu, 'status', 's') == 'okay' and get(dtb, gpu, 'compatible', 's') == 'arm,mali-bifrost'
        assert get(dtb, gpu, 'interrupt-names', 's') == 'gpu mmu job'
        assert get(dtb, gpu, 'clock-names', 's') == 'gpu bus'
        assert get(dtb, gpu, 'operating-points-v2') == get(dtb, '/opp-table-1', 'phandle')
        # Normalize only the intentional GPU differences. The full remainder
        # must match the #15 DTB, including routes, audio, OPP voltages and USB.
        reference = Path('/root/work/w603e-sc-port.Bmr9RolE/fit/rk-kernel.dtb').read_bytes()
        assert hashlib.sha256(reference).hexdigest() == '37dc841012c06f5e5594b139bf61971e39cc496c64d7bf77020c395d947bb1f6'
        ref = dtb.with_name('reference.dtb')
        ref.write_bytes(reference)
        def put(*args):
            subprocess.run(['fdtput', *args], check=True)
        put('-t', 's', ref, gpu, 'interrupt-names', 'gpu', 'mmu', 'job')
        put('-t', 's', ref, gpu, 'clock-names', 'gpu', 'bus')
        put('-d', ref, '/opp-table-1', 'rockchip,supported-hw')
        for mhz in (200, 300, 400, 600, 700, 800):
            put('-d', ref, f'/opp-table-1/opp-{mhz}000000', 'opp-supported-hw')
        for variant in ('j-600', 'j-od-800', 'm-800'):
            put('-t', 's', ref, f'/opp-table-1/opp-{variant}000000', 'status', 'disabled')
        def normalized(file):
            return subprocess.check_output(['dtc', '-qs', '-I', 'dtb', '-O', 'dts', file])
        assert normalized(ref) == normalized(dtb), 'unexpected non-GPU DTB change'
        print('PASS #16 embedded Panfrost / SMB config, six GPU OPPs and identical non-GPU DTB')
for name, data in [('boot.img', fit), ('resource.img', parts['resource'])]:
    with (pack / name).open('xb') as out:
        out.write(data)
print('PASS', profile, 'FIT, built-in SC8886, paired DTB, SBS supply, suspend, USB helper and initramfs')
