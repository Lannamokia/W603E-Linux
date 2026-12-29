#!/bin/bash
# Make an existing Debian arm64 rootfs into the W603E KDE Plasma 6 (Wayland) image.
# Run inside WSL as root:  bash tools/setup-kde-rootfs.sh [/root/work/debian-niri]
# Idempotent. Does not flash anything.
set -euo pipefail

R="${1:-/root/work/debian-niri}"
# Never re-pin the legacy userspace on a prepared Panfrost tree.
GPU=mali
if [[ -e $R/etc/apt/sources.list.d/w603e-mesa.list ]]; then
    GPU=mesa
    [[ -s $R/usr/lib/aarch64-linux-gnu/dri/panfrost_dri.so && ! -e $R/etc/apt/apt.conf.d/99-w603e-mali-links ]]
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
OVERLAY="$HERE/kde-rootfs-overlay"
[ -d "$R/etc" ] || { echo "bad rootfs: $R" >&2; exit 1; }

# ---------------------------------------------------------------- 1. packages
cp -f /usr/bin/qemu-aarch64-static "$R/usr/bin/qemu-aarch64-static"
cp -f /etc/resolv.conf "$R/etc/resolv.conf" 2>/dev/null || true
for d in proc sys dev; do mountpoint -q "$R/$d" || mount --bind "/$d" "$R/$d"; done
mountpoint -q "$R/dev/pts" || mount --bind /dev/pts "$R/dev/pts"
trap 'for d in dev/pts dev proc sys; do umount "$R/$d" 2>/dev/null || true; done' EXIT

cat > "$R/tmp/w603e-kde-setup.sh" <<'INNER'
#!/bin/bash
set -u
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq 2>&1 | tail -1
if [[ $1 == mali ]]; then
    apt-mark hold libegl1 libgles2 libgbm1 libegl-mesa0 libgl1-mesa-dri mesa-vulkan-drivers >/dev/null 2>&1 || true
fi
apt-get install -y --no-install-recommends \
  plasma-desktop plasma-workspace systemsettings kscreen powerdevil plasma-nm plasma-pa bluedevil \
  sddm sddm-theme-breeze xdg-desktop-portal-kde kde-cli-tools fcitx5-frontend-qt6 \
  dolphin konsole ark gwenview kde-spectacle breeze-gtk-theme kde-config-gtk-style kde-config-screenlocker \
  network-manager bluez pipewire wireplumber pipewire-pulse fcitx5 fcitx5-pinyin zram-tools alsa-ucm-conf pkexec libcanberra-pulse 2>&1 | tail -3
# Remove every non-KDE desktop component
PURGE=""
for p in lightdm lightdm-gtk-greeter xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-settings xfconf \
  xfce4-power-manager xfce4-power-manager-plugins xfce4-pulseaudio-plugin xfce4-notifyd xfce4-whiskermenu-plugin \
  thunar thunar-archive-plugin engrampa mousepad ristretto xfce4-terminal xfce4-taskmanager xfce4-screenshooter \
  xfce4-appfinder xfce4-helpers papirus-icon-theme blueman network-manager-gnome mako-notifier \
  niri waybar fuzzel foot greetd tuigreet seatd labwc ukui-polkit xwayland-satellite; do
  if dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"; then PURGE="$PURGE $p"; fi
done
[ -n "$PURGE" ] && apt-get purge -y $PURGE 2>&1 | tail -3
apt-get autoremove -y >/dev/null 2>&1 || true
rm -f /etc/xdg/autostart/libinput-gestures.desktop /etc/xdg/autostart/xfce4-notifyd.desktop \
      /etc/xdg/autostart/xfce4-power-manager.desktop /etc/xdg/autostart/xfsettingsd.desktop \
      /etc/xdg/autostart/polkit-ukui-authentication-agent-1.desktop /etc/xdg/autostart/baloo_file.desktop \
      /etc/xdg/autostart/blueman.desktop /etc/xdg/autostart/nm-applet.desktop /etc/xdg/autostart/mako.desktop
rm -rf /etc/xdg/xfce4 /etc/lightdm /etc/greetd /etc/skel/.config/xfce4 /etc/skel/.config/xfconf \
       /home/w603e/.config/xfce4 /home/w603e/.config/xfconf /home/w603e/.config/niri /home/w603e/.config/waybar
rm -f /usr/local/bin/niri /usr/bin/niri-session /usr/local/bin/xwayland-satellite /usr/local/bin/xwayland-satellite-es \
      /usr/local/bin/w603e-workspace /usr/local/bin/w603e-settings-menu \
      /usr/bin/libinput-gestures /usr/bin/libinput-gestures-setup /etc/libinput-gestures.conf
apt-get clean
rm -f /tmp/w603e-kde-setup.sh
INNER
chmod +x "$R/tmp/w603e-kde-setup.sh"
chroot "$R" /usr/bin/qemu-aarch64-static /bin/bash /tmp/w603e-kde-setup.sh "$GPU" 2>&1 | tail -8
rm -f "$R/usr/bin/qemu-aarch64-static" "$R/tmp/w603e-kde-setup.sh"
rm -rf "$R/var/lib/apt/lists/"* "$R/var/cache/apt/archives/"*.deb

# ---------------------------------------------------------------- 2. config overlay
rm -f "$R/etc/X11/xorg.conf.d/40-libinput.conf"
# Retire the old DPMS workaround even when updating an existing image.
rm -f "$R/etc/xdg/autostart/w603e-output-fix.desktop" \
      "$R/etc/xdg/autostart/w603e-output-fix.desktop.disabled" \
      "$R/usr/local/bin/w603e-output-fix.py"
cp -a "$OVERLAY/." "$R/"
bash "$HERE/release/hotkeys-rootfs.sh" install "$R"
# Keep existing personal kwinoutputconfig.json files on non-release roots.
chmod 755 "$R/usr/local/libexec/w603e-kscreen-osd"
chmod 644 "$R/usr/local/lib/w603e/qt6/plugins/plasma/applets/org.kde.kscreen.so" \
          "$R"/etc/systemd/user/plasma-{kscreen-osd,plasmashell}.service.d/60-w603e-mirror.conf
if [[ $GPU == mesa ]]; then bash "$HERE/release/mesa-desktop.sh" "$R"; fi
while read -r digest f; do chmod 0644 "$R/$f"; done < "$HERE/release/pdm.sha256"
install -m 755 "$HERE/w603e-gamma-check.py" "$R/usr/local/sbin/w603e-gamma-check"
chmod 755 "$R/usr/local/sbin/w603e-growfs.sh" "$R/usr/local/sbin/w603e-x11-socket.sh" \
          "$R/usr/local/bin/w603e-display" "$R/usr/local/bin/chrome-hw" \
          "$R/usr/local/bin/moonlight-hw" "$R/usr/local/bin/vlc-hw" "$R/usr/local/bin/w603e-reboot-loader"
chmod 644 "$R/usr/share/applications/w603e-display-"*.desktop "$R/usr/share/applications/"w603e-{terminal,network}.desktop
chmod 755 "$R/usr/share/applications/w603e-reboot-loader.desktop" "$R/home/w603e/Desktop/w603e-reboot-loader.desktop" "$R/etc/skel/Desktop/w603e-reboot-loader.desktop" 2>/dev/null || true

# ---------------------------------------------------------------- 3. display manager
mkdir -p "$R/etc/systemd/system/multi-user.target.wants" "$R/etc/systemd/system/graphical.target.wants"
rm -f "$R/etc/systemd/system/display-manager.service" \
      "$R/etc/systemd/system/multi-user.target.wants/lightdm.service" \
      "$R/etc/systemd/system/graphical.target.wants/lightdm.service"
ln -sf /usr/lib/systemd/system/sddm.service "$R/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/sddm.service "$R/etc/systemd/system/graphical.target.wants/sddm.service"
ln -sf /etc/systemd/system/w603e-growfs.service "$R/etc/systemd/system/multi-user.target.wants/w603e-growfs.service"
# Keep the old lid helper for rollback, but let KDE/logind own lid events.
chmod 755 "$R/usr/local/sbin/w603e-lid.py"
bash "$HERE/power-rootfs.sh" install "$R"

# ---------------------------------------------------------------- 4. KWin on vendor kernel
# vendor 6.12 drm_authmagic makes libdrm drmIsMaster() lie; KWin needs LD_PRELOAD,
# which is ignored for setcap binaries -> remove security.capability from kwin_wayland.
python3 - "$R" <<'PY'
import os, sys
p = os.path.join(sys.argv[1], "usr/bin/kwin_wayland")
try:
    os.removexattr(p, "security.capability")
except OSError:
    pass
PY

# ---------------------------------------------------------------- 5. ownership + setuid
# NOTE: chown -R clears setuid/setgid bits, so fix them afterwards.
chown -R root:root "$R"
chown -R 1000:1000 "$R/home/w603e"
S="$R"
chmod 4755 "$S/usr/bin/sudo" "$S/usr/bin/pkexec" "$S/usr/bin/su" "$S/usr/bin/passwd" "$S/usr/bin/chsh" "$S/usr/bin/chfn" \
  "$S/usr/bin/newgrp" "$S/usr/bin/gpasswd" "$S/usr/bin/mount" "$S/usr/bin/umount" \
  "$S/usr/bin/fusermount3" "$S/usr/bin/chage" "$S/usr/bin/expiry" \
  "$S/usr/lib/polkit-1/polkit-agent-helper-1" "$S/usr/lib/openssh/ssh-keysign" 2>/dev/null || true
[ -e "$S/usr/lib/dbus-1.0/dbus-daemon-launch-helper" ] && chmod 4754 "$S/usr/lib/dbus-1.0/dbus-daemon-launch-helper"
[ -e "$S/usr/bin/crontab" ] && chown root:crontab "$S/usr/bin/crontab" && chmod 2755 "$S/usr/bin/crontab"
[ -e "$S/usr/sbin/unix_chkpwd" ] && chown root:shadow "$S/usr/sbin/unix_chkpwd" && chmod 2755 "$S/usr/sbin/unix_chkpwd"
for f in "$S/usr/bin/wall" "$S/usr/bin/write"; do [ -e "$f" ] && chown root:tty "$f" && chmod 2755 "$f"; done
[ -e "$S/usr/bin/sg" ] && chown root:shadow "$S/usr/bin/sg" && chmod 2755 "$S/usr/bin/sg" || true

# ---------------------------------------------------------------- 6. self-check
fail=0
chk() { if eval "$2"; then echo "OK   $1"; else echo "FAIL $1"; fail=1; fi; }
bash "$HERE/power-rootfs.sh" check "$R"
bash "$HERE/release/check-terminals.sh" "$R"
chk "sddm installed"            "[ -x '$R/usr/bin/sddm' ]"
chk "plasma wayland session"    "[ -f '$R/usr/share/wayland-sessions/plasma.desktop' ]"
chk "sddm is display-manager"   "[ \"\$(readlink '$R/etc/systemd/system/display-manager.service')\" = /usr/lib/systemd/system/sddm.service ]"
chk "no xfce/lightdm packages"  "! chroot '$R' dpkg-query -W -f='\${Status}' xfce4-session lightdm 2>/dev/null | grep -q 'install ok installed'"
chk "drmfix preload drop-in"   "[ -f '$R/etc/systemd/user/plasma-kwin_wayland.service.d/10-es.conf' ]"
chk "libw603e-drmfix present"   "[ -f '$R/usr/local/lib/libw603e-drmfix.so' ]"
chk "kwin has no file caps"     "python3 -c 'import os,sys; sys.exit(1 if \"security.capability\" in os.listxattr(\"$R/usr/bin/kwin_wayland\") else 0)'"
chk "sudo setuid 4755"          "[ \"\$(stat -c %a '$R/usr/bin/sudo')\" = 4755 ]"
chk "pkexec setuid 4755"        "[ \"\$(stat -c %a '$R/usr/bin/pkexec')\" = 4755 ]"
chk "polkit helper setuid"      "[ \"\$(stat -c %a '$R/usr/lib/polkit-1/polkit-agent-helper-1')\" = 4755 ]"
chk "unix_chkpwd setgid"        "[ \"\$(stat -c %a '$R/usr/sbin/unix_chkpwd')\" = 2755 ]"
chk "fusermount3 setuid"        "[ \"\$(stat -c %a '$R/usr/bin/fusermount3')\" = 4755 ]"
chk "growfs service enabled"    "[ -L '$R/etc/systemd/system/multi-user.target.wants/w603e-growfs.service' ]"
chk "x11 socket service"        "[ -f '$R/etc/systemd/system/w603e-x11-socket.service' ]"
chk "w603e-display executable"  "[ -x '$R/usr/local/bin/w603e-display' ]"
chk "HDMI UCM jack"            "grep -q 'rockchip-hdmi Jack' '$R/usr/share/alsa/ucm2/Rockchip/hdmi-w603e/HiFi.conf' && test -f '$R/usr/share/alsa/ucm2/conf.d/rockchip-hdmi/rockchip-hdmi.conf'"
chk "W603E audio policy"       "test -s '$R/etc/wireplumber/wireplumber.conf.d/60-w603e-audio.conf'"
chk "TRRS jack + mono capture" "grep -q 'Headset Mic Jack' '$R/usr/share/alsa/ucm2/Rockchip/rk809-w603e/HiFi.conf' && grep -q 'ChannelPos0 MONO' '$R/usr/share/alsa/ucm2/Rockchip/rk809-w603e/HiFi.conf' && test -s '$R/usr/share/alsa/ucm2/common/pcm/split.conf'"
chk "PDM UCM + input gain"     "(cd '$R' && sha256sum -c '$HERE/release/pdm.sha256')"
chk "TRRS input priority"      "grep -q 'HiFi__Headset__source' '$R/etc/wireplumber/wireplumber.conf.d/60-w603e-audio.conf'"
chk "gamma probe installed"     "[ -x '$R/usr/local/sbin/w603e-gamma-check' ]"
chk "no DPMS output watcher"    "[ ! -e '$R/etc/xdg/autostart/w603e-output-fix.desktop' ] && [ ! -e '$R/usr/local/bin/w603e-output-fix.py' ]"
if [[ $GPU == mesa ]]; then
    bash "$HERE/release/check-mesa.sh" "$R"
else
    chk "libEGL is Rockchip libmali" "readlink -f '$R/usr/lib/aarch64-linux-gnu/libEGL.so.1' | grep -qi mali"
fi
[ "$fail" = 0 ] && echo "SETUP_KDE_ROOTFS_OK" || { echo "SETUP_KDE_ROOTFS_FAILED"; exit 1; }