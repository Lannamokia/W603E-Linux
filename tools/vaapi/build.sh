#!/bin/bash
# WSL Debian, #16. Always patch the same pinned sources before app-specific changes.
set -euo pipefail
profile=${1:?system, vlc, chrome or wiliwili}
out=$(realpath -e "${2:?output directory on J:}")
[[ $out == /mnt/j/* && -d $out ]]
here=$(cd "$(dirname "$0")" && pwd -P)
src=/root/work/rockchip-vaapi/src
mpp=/root/work/mpp
cd "$src"
sha256sum -c --quiet <<'CHECK'
49badb7fcda13665c2cde530ff3d03c0de133ab6698bb05ffc2dbdb9c88d437b  rockchip_drv_video.c
5fae9c5876c15b9ec55fad91a6667ce743bb9745071666a2ad1ec0017c2df204  h264.c
cb4dcfbf6b53bad3e163def9c3d6bfd2e42b025c63cd4003a56474d342c99dc6  h264.h
ed1e91b5d70c058b91b4f67fcda41e3db0d2c8931a9bfbf683efe2ee5e213528  bs.h
CHECK
work=$(mktemp -d "$out/.va.XXXXXXXX")
trap 'rm -f -- "$work"/{h264.c,h264.h,rockchip_drv_video.c,rockchip_drv_video.so}; rmdir "$work"' EXIT
cp h264.c h264.h rockchip_drv_video.c "$work/"
apply() {
    patch -d "$work" -p1 --batch --forward --no-backup-if-mismatch --reject-file=- --fuzz=0 --silent < "$here/$1"
}
apply h264-iq.patch
flags=(-O2)
case $profile in
    system) ;;
    wiliwili) apply ../wiliwili/va-reset.patch ;;
    vlc|chrome)
        apply ../vlc/va-vlc.patch
        flags=(-O3 -mcpu=cortex-a55 -I"$here/../vlc")
        if [[ $profile == chrome ]]; then
            apply ../chrome/va-chrome.patch
            flags+=(-I"$here/../chrome")
        fi ;;
    *) echo "Unknown VA-API profile: $profile" >&2; exit 2 ;;
esac
sed -i 's@<rockchip/\([a-z_]*\.h\)>@<\1>@g' "$work/rockchip_drv_video.c"
aarch64-linux-gnu-gcc "${flags[@]}" -Wall -Wextra -Wno-unused-parameter -Werror=implicit-function-declaration -fPIC -shared \
    -I/root/work/va-dev/usr/include -I"$mpp/inc" -I"$src" \
    "$work/rockchip_drv_video.c" "$work/h264.c" -Wl,-z,defs -L"$mpp/build-arm64/mpp" \
    -lrockchip_mpp -lpthread -ldl -o "$work/rockchip_drv_video.so"
mv -T "$work/rockchip_drv_video.so" "$out/rockchip_drv_video.so"
sha256sum "$out/rockchip_drv_video.so"
