#!/bin/bash
# Copy only the driver sources; do not edit or install the kernel under test.
set -euo pipefail
if [[ $# != 4 ]]; then echo "usage: $0 KERNEL BUILD W103D_TEST_RX_ENHANCE_PY NEW_OUTPUT_DIR" >&2; exit 2; fi
here=$(cd "$(dirname "$0")" && pwd -P)
k=$(realpath -e "$1"); b=$(realpath -e "$2"); test_rx=$(realpath -e "$3")
patch="$here/../patches/linux-6.12-w603e-mt7663-sdio-rfc.patch"
[[ -s $b/Module.symvers && -s $b/include/generated/autoconf.h && -s $patch ]]
git -C "$k" apply --check "$patch"
mkdir -- "$4"; out=$(realpath -e "$4")
mt=drivers/net/wireless/mediatek/mt76
bt=drivers/bluetooth
mkdir -p "$out/$mt"/{mt7615,mt7663s} "$out/$bt"
cp "$k/$mt/mt7663s/"{*.h,*.c,Makefile} "$out/$mt/mt7663s/"
cp "$k/$mt/"*.h "$out/$mt/"
cp "$k/$mt/mt7615/"*.h "$out/$mt/mt7615/"
cp "$k/$bt/"{h4_recv.h,btmtk*.h,btmtksdio.c} "$out/$bt/"
( cd "$out" && patch --batch --fuzz=0 -p1 < "$patch" )
printf 'obj-m := %s/ %s/mt7663s/\n' "$bt" "$mt" > "$out/Makefile"
printf 'obj-m := btmtksdio.o\n' > "$out/$bt/Makefile"
python3 "$here/test-w103d-sdio.py" "$out" "$test_rx"
make -s -C "$k" O="$b" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M="$out" -j4 modules
for f in "$out/$bt/btmtksdio.ko" "$out/$mt/mt7663s/mt7663s.ko"; do
    readelf -h "$f" | grep -F AArch64
    readelf -p .modinfo "$f" | grep -F "vermagic=$(cat "$b/include/config/kernel.release") "
    sha256sum "$f"
done
