#!/bin/bash
# Run via unshare -m --propagation private. Writes go exclusively to tmpfs.
set -Eeuo pipefail
export LC_ALL=C
P=$(realpath "$(dirname "$0")/../..")
W=$(realpath -e "${1:?pass the work directory}")
T=$(mktemp -d /tmp/w603e-rc.XXXXXXXX)
mount -t tmpfs -o size=128M,mode=0700 tmpfs "$T"
trap 'cd /; if mountpoint -q "$T/root"; then umount "$T/root"; fi; if mountpoint -q "$T/base"; then umount "$T/base"; fi; umount "$T" && rmdir "$T"' EXIT
mkdir "$T"/{root,upper,work,base}
mount -t ext4 -o loop,ro,noload "$W/rkaf-unpacked/rootfs.img" "$T/base"
mount -t overlay -o lowerdir="$T/base",upperdir="$T/upper",workdir="$T/work" overlay "$T/root"
R=$T/root
cd "$R"
for n in sddm.service NetworkManager.service w603e-growfs.service w603e-usb-recover.service w603e-usb-host.service w603e-sbs-notify.service w603e-x11-socket.service; do printf '%s ' "$n"; systemctl --root="$R" is-enabled "$n"; done
for n in ssh.service ssh.socket; do state=$(systemctl --root="$R" is-enabled "$n" || :); echo "$n $state"; test "$state" = disabled; done
systemd-analyze --root="$R" --man=no --generators=no verify graphical.target w603e-first-login.service sddm.service w603e-growfs.service w603e-usb-recover.service w603e-usb-host.service w603e-sbs-notify.service upower.service systemd-suspend.service ssh.service sshd-keygen.service
bash "$P/tools/power-rootfs.sh" check "$T/base"
bash "$P/tools/release/check-terminals.sh" "$T/base"
bash "$P/tools/release/display-rootfs.sh" check "$T/base"
bash "$P/tools/release/hotkeys-rootfs.sh" check "$T/base"
profile=${2:-power1}
[[ $profile == power1 || $profile == test15 || $profile == test15-smb || $profile == mesa16 ]]
pins=test15.sha256
version='#15 SMP Tue Dec 29 01:19:52 CST 2026'
if [[ $profile == mesa16 ]]; then
    pins=mesa16.sha256
    version='#16 SMP Tue Dec 29 02:56:00 CST 2026'
    bash "$P/tools/release/check-smb.sh" "$T/base" mesa16 r4
    [[ -d usr/local/lib/w603e-vlc && -d usr/local/lib/w603e-chrome && ! -e usr/sbin/policy-rc.d && ! -e tmp/flatpack16 ]]
    bash "$P/tools/release/check-mesa.sh" "$R" --smoke
    chroot --userspec=1000:1000 "$R" /usr/bin/env HOME=/tmp LD_BIND_NOW=1 /usr/local/bin/vlc-hw --version | grep -F 'VLC version 3.0.24'
    bash "$P/tools/release/memory-rootfs.sh" check "$T/base"
    bash "$P/tools/release/flatpak-rootfs.sh" check "$T/base"
    bash "$P/tools/wiliwili/rootfs.sh" check "$T/base"
    bash "$P/tools/smb/kio/rootfs.sh" check "$T/base"
    bash "$P/tools/smb/rootfs.sh" check "$T/base"
    # First-login and preference writes are confined to the disposable overlay.
    desktop_user=(chroot --userspec=1000:1000 "$R" /usr/bin/env -i HOME=/home/w603e LC_ALL=zh_CN.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin)
    "${desktop_user[@]}" xdg-user-dirs-update
    desktop=$("${desktop_user[@]}" xdg-user-dir DESKTOP)
    [[ $desktop == /home/w603e/Desktop && -x $R$desktop/w603e-wiliwili-hwdec.desktop && -x $R$desktop/w603e-reboot-loader.desktop ]]
    echo 'PASS: KDE first-login desktop under zh_CN contains both launcher files'
    "${desktop_user[@]}" python3 -IB - < "$P/tools/wiliwili/test-launcher.py"
    bash "$P/tools/drm-mem/rootfs.sh" check "$T/base"
fi
if [[ $profile == test15-smb ]]; then
    bash "$P/tools/release/check-smb.sh" "$T/base"
    (cd "$T/base/usr/lib/modules/6.12.69-g470f9dccbdc4-dirty/kernel" && sha256sum -c /root/work/w603e-next/modules.sha256)
fi
if [[ $profile != power1 ]]; then
    (cd "$W/rkaf-unpacked" && sha256sum -c "$P/tools/release/$pins")
    cmp "$T/base/usr/local/sbin/w603e-charge-monitor" "$P/tools/monitor-sc8886.py"
    chroot . /usr/local/sbin/w603e-charge-monitor --help
    grep -Fq "$version" usr/local/sbin/w603e-usb-host
    grep -Fq 'ExecCondition=/usr/bin/grep -Fxq "#14 SMP Mon Dec 28 21:42:34 CST 2026"' etc/systemd/system/w603e-sbs-notify.service
fi
chroot . /usr/bin/id w603e
chroot . /usr/bin/passwd -S root
chroot . /usr/bin/passwd -S w603e
chroot . /usr/bin/alsaucm --version
chroot . /usr/bin/wireplumber --version
chroot . /usr/bin/pipewire --version
chroot . /usr/sbin/visudo -c
python3 "$P/tools/release/test-first-login.py" "$R"
test -f "$T/base/etc/w603e-setup-pending"
chroot "$T/base" /usr/bin/passwd -S w603e | grep '^w603e L '
for n in $(cat /root/work/rk612/headset-v3/files); do cmp "$T/base/$n" "$P/tools/kde-rootfs-overlay/$n"; done
(cd "$T/base" && sha256sum -c "$P/tools/release/pdm.sha256")
if [[ $profile == mesa16 ]]; then bash "$P/tools/release/test-swapfile.sh" "$R"; fi
echo 'PASS official extracted rootfs: boot unit dependencies, arm64 utilities, PAM retry, v3 audio and PDM configuration, pristine locked image'
