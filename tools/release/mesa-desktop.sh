#!/bin/bash
# Apply last: the shared overlay and the #15 image still support libmali.
set -Eeuo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
R=$(realpath -e "${1:?offline ARM64 root}")
[[ $EUID == 0 && $R != / && -e $R/etc/apt/sources.list.d/w603e-mesa.list && -s $R/usr/lib/aarch64-linux-gnu/dri/panfrost_dri.so ]]
cd "$R"
rm -f etc/apt/apt.conf.d/99-w603e-mali-links usr/local/sbin/w603e-mali-links.sh usr/local/lib/w603e-sdl-egl.so \
    etc/profile.d/kwin-es.sh etc/systemd/user/plasma-{ksmserver,kaccess}.service.d/10-no-glx.conf
sed -i '/^# Wayland KDE with Rockchip libmali/d; /^# KWin uses OpenGL ES backend/d; /^KWIN_COMPOSE=/d; /^QT_QUICK_BACKEND=/d; /^QT_WAYLAND_DISABLE_HW_INTEGRATION=/d; /^QT_XCB_GL_INTEGRATION=/d' etc/environment
sed -i '/^Environment=KWIN_COMPOSE=/d' etc/systemd/user/plasma-kwin_wayland.service.d/10-es.conf
for home in home/w603e etc/skel; do
    envdir=$home/.config/plasma-workspace/env
    owner=0:0; if [[ $home == home/w603e ]]; then owner=1000:1000; fi
    IFS=: read -r u g <<< "$owner"
    for d in "$home/.config/plasma-workspace" "$envdir"; do
        if [[ ! -d $d ]]; then install -d -m 0755 -o "$u" -g "$g" "$d"; fi
    done
    rm -f "$envdir"/{kwin-es,qt-software}.sh
    printf 'export QT_QPA_PLATFORM=wayland\n' > "$envdir/wayland.sh"
    chown "$owner" "$envdir/wayland.sh"; chmod 0644 "$envdir/wayland.sh"
done
sed -i '/mali0/d; /Rockchip Mali kbase device/d; s/KERNEL=="card0"/KERNEL=="card[0-9]*"/' etc/udev/rules.d/99-w603e{,-gpu}.rules
sed -i '/--render-node-override=/d' usr/local/bin/chrome-hw
sed -i -E 's/ --render-node-override=[^ ]+//; s/Rockchip libmali/Mesa Panfrost/' etc/chromium.d/rockchip-flags
sed -i '/^export SDL_VIDEO_EGL_DRIVER=/d; /^export SDL_VIDEO_X11_FORCE_EGL=/d' usr/local/bin/moonlight-hw
sed -i '/^export QT_XCB_GL_INTEGRATION=/d; /^export EGL_PLATFORM=wayland/d' usr/local/bin/vlc-hw
# This patched client was linked against the vendor EGL SONAME. Its GLES
# imports already use libGLESv2; bind the remaining EGL imports to GLVND.
moon=usr/local/bin/moonlight-qt
if patchelf --print-needed "$moon" | grep -Fxq libmali.so.1; then
    echo "fd8de8b8d429644dcbf921d2b5ab558d1a248bd62e95ff69634a266cb600204a  $moon" | sha256sum -c -
    patchelf --replace-needed libmali.so.1 libEGL.so.1 "$moon"
fi
install -m 0755 "$here/../w603e-gamma-check.py" usr/local/sbin/w603e-gamma-check
install -m 0755 "$here/w603e-gpu-check" usr/local/bin/
install -Dm0644 "$here/90-w603e-x11.conf" usr/share/drirc.d/90-w603e-x11.conf
install -m 0755 "$here/w603e-x11-run" usr/local/bin/
