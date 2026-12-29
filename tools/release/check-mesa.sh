#!/bin/bash
# Safe on a mounted read-only image. --smoke uses an isolated overlay/copy.
set -Eeuo pipefail
export LC_ALL=C
trap 'echo "Mesa check failed: $LINENO $BASH_COMMAND" >&2' ERR
here=$(cd "$(dirname "$0")" && pwd -P)
R=$(realpath -e "${1:?supply the staged root}")
[[ $R != / && -e $R/etc/apt/sources.list.d/w603e-mesa.list ]]
cd "$R"
L=usr/lib/aarch64-linux-gnu
for n in libegl-mesa0 libgl1-mesa-dri libglx-mesa0 mesa-libgallium libgbm1 mesa-vulkan-drivers libegl1 libgles1 libgles2 libgl1 libglx0; do
    read -r arch state ver <<< "$(dpkg-query --admindir="$R/var/lib/dpkg" -W -f='${Architecture} ${db:Status-Abbrev} ${Version}' "$n")"
    [[ $arch == arm64 && $state == ii ]]
    if [[ $n == *mesa* || $n == libgbm1 ]]; then [[ $ver == 26.1.6-1~bpo13+1 ]]; fi
    md5sum --quiet -c "var/lib/dpkg/info/$n:arm64.md5sums"
done
for f in "$L"/{libEGL.so.1,libEGL_mesa.so.0,libGLX_mesa.so.0,libGLESv1_CM.so.1,libGLESv2.so.2,libgbm.so.1,libvulkan_panfrost.so,dri/{panfrost,rockchip}_dri.so} usr/share/vulkan/icd.d/panfrost_icd.json; do
    [[ -s $f && $(realpath "$f") == "$R/usr/"* ]]
done
grep -qF 'libEGL_mesa.so.0' usr/share/glvnd/egl_vendor.d/50_mesa.json
grep -aqF panfrost "$L"/libgallium-*.so
for f in etc/apt/apt.conf.d/99-w603e-mali-links usr/local/sbin/w603e-mali-links.sh usr/local/lib/w603e-sdl-egl.so "$L"/{mali,mesa-orig,libmali.so.1}; do [[ ! -e $f && ! -L $f ]]; done
[[ -z $(find usr lib opt -name 'libmali*' -print -quit) && -z $(getcap usr/bin/kwin_wayland) ]]
if grep -rInE 'Dummy package: Mesa|libmali|mali0|render-node-override=|w603e-sdl-egl|KWIN_COMPOSE=|QT_QUICK_BACKEND=|QT_WAYLAND_DISABLE_HW_INTEGRATION=|QT_XCB_GL_INTEGRATION=|LIBGL_ALWAYS_SOFTWARE=' var/lib/dpkg/status etc/{environment,udev/rules.d,chromium.d,systemd/user,profile.d,skel/.config} home/w603e/.config usr/local/{bin,sbin} 2>/dev/null; then exit 1; fi
! grep -q '^QT_QPA_PLATFORM=' etc/environment || exit 1
for n in video render; do grep -Eq "^$n:.*[:,]w603e(,|$)" etc/group; done
for f in {home/w603e,etc/skel}/.config/plasma-workspace/env/wayland.sh; do grep -Fxq 'export QT_QPA_PLATFORM=wayland' "$f"; done
# Only an unmodified input tree may carry the pre-IQ driver.
if [[ -z ${2:-} && ! -e usr/local/lib/w603e-chrome && ! -e usr/local/lib/w603e-vlc ]]; then
    bash "$here/../vaapi/rootfs.sh" base "$R"
else
    [[ -d usr/local/lib/w603e-chrome && -d usr/local/lib/w603e-vlc ]]
    bash "$here/../vaapi/rootfs.sh" check "$R"
fi
global_va=(etc/environment usr/local/bin/moonlight-hw)
if [[ -d usr/local/lib/w603e-chrome ]]; then
    bash "$here/../chrome/rootfs.sh" check "$R"
else
    # The immutable #16 build base still uses the shared driver.
    global_va+=(usr/local/bin/chrome-hw)
fi
if [[ -d usr/local/lib/w603e-vlc ]]; then
    bash "$here/../vlc/rootfs.sh" check "$R"
else
    # The pristine #16 base predates the private VLC driver.
    global_va+=(usr/local/bin/vlc-hw)
    grep -Fq 'LD_PRELOAD=/usr/local/lib/w603e-hevc-ps.so' usr/local/bin/vlc-hw
fi
for f in "${global_va[@]}"; do
    grep -Fq LIBVA_DRIVER_NAME=rockchip "$f"
    grep -Fq LIBVA_DRIVERS_PATH=/usr/lib/aarch64-linux-gnu/dri "$f"
done
for f in usr/local/bin/{chrome-hw,moonlight-hw,vlc-hw,w603e-gpu-check,w603e-x11-run}; do [[ -x $f ]]; sh -n "$f"; done
grep -Fq 'LD_PRELOAD=/usr/local/lib/w603e-hevc-ps.so' usr/local/bin/moonlight-hw
for f in usr/{local/,}share/applications/google-chrome.desktop; do grep -q '^Exec=/usr/local/bin/chrome-hw %U' "$f"; done
grep -Fq 'VaapiVideoDecodeLinuxGL' usr/local/bin/chrome-hw
grep -Fq 'KWIN_USE_BUFFER_AGE=0' etc/systemd/user/plasma-kwin_wayland.service.d/10-es.conf
grep -Fq 'LD_PRELOAD=/usr/local/lib/libw603e-drmfix.so' etc/systemd/user/plasma-kwin_wayland.service.d/10-es.conf
cmp "$here/w603e-gpu-check" usr/local/bin/w603e-gpu-check
cmp "$here/90-w603e-x11.conf" usr/share/drirc.d/90-w603e-x11.conf
cmp "$here/w603e-x11-run" usr/local/bin/w603e-x11-run
if grep -rEn '^(export[[:space:]]+)?DRI_PRIME=' etc/environment etc/profile.d {home/w603e,etc/skel}/.config/plasma-workspace/env; then exit 1; fi
cmp "$here/../w603e-gamma-check.py" usr/local/sbin/w603e-gamma-check
sha256sum --quiet -c - <<'HASH'
b266e479f9c51e0d4442946ad98251f1af027bcba85ba171758b67e244365481  usr/local/lib/libw603e-drmfix.so
4c2908ac9cde99d7caa3c8f60df0395ea315415bcc015fffedd655e6f4b3b900  usr/local/lib/w603e-hevc-ps.so
2a3be15304b4e337e52d03f1ca52231f73a560c56b6192a866c159aa8995bca6  usr/lib/aarch64-linux-gnu/librockchip_mpp.so.0
HASH
for name in libEGL.so.1 libGLESv2.so.2; do grep -Fxq "$name" <<< "$(patchelf --print-needed usr/local/bin/moonlight-qt)"; done
echo 'PASS: Mesa 26.1.6 / Panfrost + Rockchip DRI, GLVND, KWin, MPP, VA-API, HEVC and application launchers'
if [[ ${2:-} == --smoke ]]; then
    for f in usr/bin/{kwin_wayland,plasmashell,vlc} usr/local/bin/moonlight-qt opt/google/chrome/chrome "$L"/{libEGL_mesa.so.0,libGLX_mesa.so.0,libvulkan_panfrost.so,dri/{rockchip_drv_video,panfrost_dri}.so,qt6/plugins/kf6/kio/smb.so}; do
        loaded=$(chroot . /lib/ld-linux-aarch64.so.1 --list "/$f" 2>&1) || { echo "$f: $loaded" >&2; exit 1; }
        [[ $loaded != *libmali* && $loaded != *'not found'* ]]
    done
    chroot . /usr/bin/env QT_QPA_PLATFORM=offscreen LD_BIND_NOW=1 /usr/local/bin/moonlight-hw --version 2>&1 | grep 'Moonlight 6.2.0'
    echo 'Headless software test under qemu (not the target GPU):'
    chroot . /usr/bin/env LIBGL_ALWAYS_SOFTWARE=1 MESA_SHADER_CACHE_DISABLE=true LP_NUM_THREADS=1 /usr/bin/eglinfo -B -p surfaceless -a gles | grep -E 'OpenGL ES profile version: .*Mesa 26\.1\.6'
    echo 'PASS: ARM64 dynamic loader, Moonlight, surfaceless EGL/GLES'
fi
