#!/bin/bash
set -Eeuo pipefail
p=$(cd "$(dirname "$0")/.." && pwd -P)
w=$(realpath -e "$1")
cd "$w/pack"
[[ ! -e update.img && ! -e update.raw.img ]]
for f in package-file parameter.txt MiniLoaderAll.bin uboot.img misc.img resource.img boot.img rootfs.img; do test -s "$f"; done
sha256sum -c "$p/tools/release/mesa16.sha256"
echo "$(cat ../checks/rootfs.sha256)  rootfs.img" | sha256sum -c -
wineboot -i
wine "$p/inputs/AFPTool.exe" -pack ./ update.raw.img
[[ $(stat -c%s update.raw.img) -gt $(stat -c%s rootfs.img) ]]
wine "$p/inputs/RKImageMaker.exe" -RK3568 MiniLoaderAll.bin update.raw.img update.img -os_type:androidos
[[ $(stat -c%s update.img) -eq $(( $(stat -c%s update.raw.img) + $(stat -c%s MiniLoaderAll.bin) + 134 )) ]]
cd "$w"
mkdir rkfw-unpacked rkaf-unpacked delivery
wine "$p/inputs/RKImageMaker.exe" -unpack '.\pack\update.img' '.\rkfw-unpacked'
wine "$p/inputs/AFPTool.exe" -unpack '.\rkfw-unpacked\firmware.img' '.\rkaf-unpacked'
ln pack/update.img delivery/update.img
python3 "$p/tools/release/verify-rkfw.py" "$w" "$w/delivery" mesa16 | tee checks/roundtrip.txt
