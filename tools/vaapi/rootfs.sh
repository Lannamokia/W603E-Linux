#!/bin/bash
# The base stays immutable. Install the shared driver only in a staged tree.
set -Eeuo pipefail
trap 'echo "Rockchip VA-API: $LINENO $BASH_COMMAND" >&2' ERR
mode=${1:?base, install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && -f $root/etc/debian_version ]]
cd "$root"
so=usr/lib/aarch64-linux-gnu/dri/rockchip_drv_video.so
[[ -f $so && ! -L $so && $(realpath -e "$so") == "$root/$so" ]]
base=738cca48d34a7e5603eed168ed0495445b8a87c882f295ef3d51befdb5ee8df6
fixed=4a48c4391da186cc62cea88253fc3d3530e82c967c09327151beb5435842ff05
case $mode in
    base|install) echo "$base  $so" | sha256sum --quiet -c - ;;
    check) ;;
    *) exit 2 ;;
esac
if [[ $mode == base ]]; then exit 0; fi
if [[ $mode == install ]]; then
    out=$(realpath -e "${3:?build directory on J:}")
    [[ $out == /mnt/j/* ]]
    mkdir "$out/vaapi"
    bash "$here/build.sh" system "$out/vaapi"
    echo "$fixed  $out/vaapi/rockchip_drv_video.so" | sha256sum --quiet -c -
    install -m755 "$out/vaapi/rockchip_drv_video.so" "$so"
fi
echo "$fixed  $so" | sha256sum --quiet -c -
[[ $(stat -c '%a:%u:%g' "$so") == 755:0:0 ]]
deps=$(chroot . /lib/ld-linux-aarch64.so.1 --list "/$so" 2>&1) || { echo "$deps" >&2; exit 1; }
[[ $deps == *librockchip_mpp.so.1* && $deps != *'not found'* ]]
echo 'PASS: system Rockchip VA-API with H.264 IQ scaling lists'
