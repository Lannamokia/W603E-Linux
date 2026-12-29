#!/usr/bin/env python3
"""Relink the #16 ARM64 MPP with an app-only SoC fallback. No in-tree writes."""
import argparse
import hashlib
from pathlib import Path
import shlex
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('out', type=Path, help='Output directory outside the MPP tree')
parser.add_argument('--src', type=Path, default=Path('/root/work/mpp'))
args = parser.parse_args()
src = args.src.resolve()
build = src / 'build-arm64'
out = args.out.resolve()
if out == src or src in out.parents:
    parser.error('choose an out-of-tree output directory')
original = build / 'mpp/librockchip_mpp.so.0'
if hashlib.sha256(original.read_bytes()).hexdigest() != '2a3be15304b4e337e52d03f1ca52231f73a560c56b6192a866c159aa8995bca6':
    raise SystemExit('Expected the W603E #16 MPP build (9b56348)')
source = (src / 'osal/mpp_soc.c').read_text()
match = '        mpp_err("open %s error\\n", path);'
if source.count(match) != 1:
    raise SystemExit('Unexpected SoC detection code')
source = source.replace('#include <string.h>', '#include <string.h>\n#include <stdlib.h>')
source = source.replace(match, '''        /* Flatpak hides the device tree. Never guess a SoC for other apps. */
        const char *app = getenv("FLATPAK_ID");
        if (app && !strcmp(app, "cn.xfangfang.wiliwili")) {
            snprintf(name, size, "rockchip,rk3568");
            return;
        }
''' + match)
flags = []
for line in (build / 'osal/CMakeFiles/osal.dir/flags.make').read_text().splitlines():
    if line.startswith(('C_DEFINES =', 'C_INCLUDES =', 'C_FLAGS =')):
        flags.extend(shlex.split(line.partition('=')[2]))
link = shlex.split((build / 'mpp/CMakeFiles/rockchip_mpp.dir/link.txt').read_text())
link = [x for x in link if not x.startswith('-Wl,--dependency-file=')]
if link[0] != '/usr/bin/aarch64-linux-gnu-gcc' or link.count('-o') != 1:
    raise SystemExit('Unexpected linker command')
out.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=out) as tmp:
    tmp = Path(tmp)
    c = tmp / 'mpp_soc.c'
    c.write_text(source)
    obj = tmp / 'mpp_soc.c.o'
    so = tmp / 'librockchip_mpp.so.1'
    subprocess.run([link[0], *flags, '-c', c, '-o', obj], cwd=build / 'osal', check=True)
    link[link.index('../osal/CMakeFiles/osal.dir/mpp_soc.c.o')] = str(obj)
    link[link.index('-o') + 1] = str(so)
    subprocess.run(link, cwd=build / 'mpp', check=True)
    subprocess.run(['aarch64-linux-gnu-strip', '--strip-unneeded', so], check=True)
    print(hashlib.sha256(so.read_bytes()).hexdigest(), so.name)
    so.replace(out / so.name)
