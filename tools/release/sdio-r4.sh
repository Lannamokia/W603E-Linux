#!/bin/bash
# Apply to the disposable root only. Keep the #16 boot FIT and base manifest intact.
set -Eeuo pipefail
mode=${1:?install or check}
R=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
D=/root/work/w603e-mesa16
rel=6.12.69-g470f9dccbdc4-dirty
M=$R/usr/lib/modules/$rel
pins=$here/mesa16-sdio-r4.sha256
[[ $R != / && -d $M && $(realpath -e "$M") == "$M" ]]
cd "$M"
if [[ $mode == install ]]; then
    checks=$(realpath -e "${3:?J drive checks dir}")
    [[ $R == /tmp/w603e-rc.*/root && $checks == /mnt/j/*/checks ]]
    sha256sum --quiet -c "$here/mesa16-modules.sha256"
    cache=/mnt/j/w603e-build-cache/mesa16/sdio-r4
    patch=$here/../../patches/linux-6.12-w603e-mt7663-sdio-rfc.patch
    echo "dcec8ee064f54be296c0c3be0fd448f0ec174e1b14798272d56c47177cb7dc2a  $patch" | sha256sum --quiet -c -
    if [[ ! -e $cache ]]; then
        bash "$here/../check-w103d-sdio.sh" "$D/kernel" "$D/build" \
            /root/work/w103d/extract/compile-kernel/tools/mt76/tests/test_rx_enhance.py "$cache"
    fi
    while read -r hash path; do
        [[ $path == kernel/drivers/* && -f $path && ! -L $path ]]
        aarch64-linux-gnu-strip -g -o "$checks/${path##*/}" "$cache/${path#kernel/}"
        echo "$hash  $checks/${path##*/}" | sha256sum --quiet -c -
        install -m 0644 "$checks/${path##*/}" "$path"
    done < "$pins"
    depmod -b "$R" -e -F "$D/build/System.map" "$rel" 2> "$checks/depmod.log" || { cat "$checks/depmod.log" >&2; exit 1; }
    if [[ -s $checks/depmod.log ]]; then cat "$checks/depmod.log" >&2; exit 1; fi
else
    [[ $mode == check ]]
fi
# Substitute exactly two pins; every other shipped module stays pinned to #16.
awk 'NR==FNR {p[$2]=$1;next} $2 in p {print p[$2] "  " $2; n++;next} {print} END {if(n!=2)exit 1}' \
    "$pins" "$here/mesa16-modules.sha256" | sha256sum --quiet -c -
sha256sum -c "$pins"
for m in mt7663s btmtksdio; do
    [[ $(modinfo -b "$R" -k "$rel" -F vermagic "$m") == "$rel SMP mod_unload aarch64"* ]]
done
deps=$(modprobe -d "$R" -S "$rel" -C /dev/null --show-depends mt7663s)
[[ $deps == *'/btmtksdio.ko'*'/mt7663s.ko'* ]]
params=$(modinfo -b "$R" -k "$rel" -F parmtype mt7663s)
[[ $params == *rx_bounce_reads:ulong* && $params == *rx_bounce_drops:ulong* ]]
echo 'PASS: MT7663S R4 pinned WiFi + Bluetooth, vermagic, dependency order and RX counters'
