#!/bin/bash
# Install VLC-only libraries, leaving VA-API and the other launchers intact.
set -Eeuo pipefail
trap 'echo "VLC check failed: $LINENO $BASH_COMMAND" >&2' ERR
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && ( $mode == install || $mode == check ) ]]
cd "$root"
lib=usr/local/lib/w603e-vlc
launcher=usr/local/bin/vlc-hw
plugins=usr/lib/aarch64-linux-gnu/vlc/plugins
[[ -x usr/bin/vlc && -x $launcher && ! -L $launcher && ! -L $lib ]]
if [[ $mode == install ]]; then
    out=$(realpath -e "${3:?J drive build directory}")
    [[ $out == /mnt/j/* && ! -e $lib ]]
    mkdir "$out/vlc"
    bash "$here/build.sh" "$out/vlc"
    install -d -m 0755 "$lib"
    install -m 0644 "$out/vlc/"{rockchip_drv_video,hevc-ps}.so "$lib/"
    install -m 0755 "$here/vlc-hw" "$launcher"
fi
cmp "$here/vlc-hw" "$launcher"
sh -n "$launcher"
[[ $(stat -c '%a:%u:%g' "$launcher") == 755:0:0 && $(stat -c '%a:%u:%g' "$lib") == 755:0:0 ]]
grep -Fxq 'Exec=/usr/local/bin/vlc-hw --started-from-file %U' usr/local/share/applications/vlc.desktop
# Pin the binaries from the board test, including the unchanged HEVC shim.
sha256sum --quiet -c - <<'HASH'
c3519d452c655e2eb523c6a599949be767aa3c58bde9b6000e0d51d17c607271  usr/local/bin/vlc-hw
f501ff6c23f2617ed661502d13c868c03d83ad5dc83cdb66d6aba624ecd2be6b  usr/local/lib/w603e-vlc/rockchip_drv_video.so
7564b1da4dbb1c396ae08ed82f58d618938fbd7e75a1c4c809b80f67822bfa59  usr/local/lib/w603e-vlc/hevc-ps.so
4c2908ac9cde99d7caa3c8f60df0395ea315415bcc015fffedd655e6f4b3b900  usr/local/lib/w603e-hevc-ps.so
HASH
for f in "$lib"/{hevc-ps,rockchip_drv_video}.so; do
    [[ $(stat -c '%a:%u:%g' "$f") == 644:0:0 && ! -L $f ]]
done
for f in "$lib"/{hevc-ps,rockchip_drv_video}.so "$plugins"/{gui/libqt,codec/libavcodec,video_output/lib{egl_x11,gl,glconv_vaapi_x11}}_plugin.so; do
    [[ -s $f ]]
    deps=$(chroot . /lib/ld-linux-aarch64.so.1 --list "/$f" 2>&1) || { echo "$deps" >&2; exit 1; }
    [[ $deps != *'not found'* ]]
done
[[ -s usr/lib/aarch64-linux-gnu/libavcodec.so.61 ]]
echo 'PASS: VLC private VA-API, HEVC PS, Qt, egl_x11, glconv_vaapi_x11; shared H.264 IQ patch'
