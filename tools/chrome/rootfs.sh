#!/bin/bash
# Install only in the offline Mesa rootfs, never in the pristine build base.
set -Eeuo pipefail
trap 'echo "Chrome VA check failed: $LINENO $BASH_COMMAND" >&2' ERR
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && ( $mode == install || $mode == check ) ]]
cd "$root"
lib=usr/local/lib/w603e-chrome
so=$lib/rockchip_drv_video.so
launcher=usr/local/bin/chrome-hw
[[ -x $launcher && ! -L $launcher && ! -L $lib && ! -L $so ]]
if [[ $mode == install ]]; then
    out=$(realpath -e "${3:?J drive build directory}")
    [[ $out == /mnt/j/* && ! -e $lib ]]
    echo "073cf73ee75ce1b929804aca935562f626e96b80c5b151ea6d5bec8da1928e75  $launcher" | sha256sum --quiet -c -
    mkdir "$out/chrome"
    bash "$here/build.sh" "$out/chrome"
    install -d -m 0755 "$lib"
    install -m 0644 "$out/chrome/rockchip_drv_video.so" "$so"
    sed -i 's|^export LIBVA_DRIVERS_PATH=/usr/lib/aarch64-linux-gnu/dri$|export LIBVA_DRIVERS_PATH=/usr/local/lib/w603e-chrome|' "$launcher"
fi
sh -n "$launcher"
grep -Fxq 'export LIBVA_DRIVER_NAME=rockchip' "$launcher"
grep -Fxq "export LIBVA_DRIVERS_PATH=/$lib" "$launcher"
[[ $(stat -c '%a:%u:%g' "$launcher") == 755:0:0 && $(stat -c '%a:%u:%g' "$lib") == 755:0:0 ]]
[[ $(stat -c '%a:%u:%g' "$so") == 644:0:0 ]]
sha256sum --quiet -c - <<'HASH'
88d13a8a62f994eccf3559405450aa70bbfae19b187f94ef2a453df78c39887e  usr/local/bin/chrome-hw
2183a65b53293a67722d10a9913c17b3f0fa5f5a4d464b66fb926ec233e219a5  usr/local/lib/w603e-chrome/rockchip_drv_video.so
HASH
deps=$(chroot . /lib/ld-linux-aarch64.so.1 --list "/$so" 2>&1) || { echo "$deps" >&2; exit 1; }
[[ $deps == *librockchip_mpp.so.1* && $deps != *'not found'* ]]
echo 'PASS: Chrome private VA-API, HEVC PS from VA, P010; shared H.264 IQ patch'
