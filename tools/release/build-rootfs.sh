#!/bin/bash
# WSL Debian, as root: bash tools/release/build-rootfs.sh /mnt/j/<new-work-directory>
# Requires arm64 binfmt (F), e2fsprogs, rsync and enough RAM for a private tmpfs.
set -Eeuo pipefail
export LC_ALL=C
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR
here=$(cd "$(dirname "$0")" && pwd -P)
project=$(realpath "$here/../..")
work=$(realpath -e "${1:?pass a new working directory}")
base=/root/work/debian-niri
fit=/root/work/rk612/headset-v3
profile=${2:-power1}
[[ $profile == power1 || $profile == test15 || $profile == test15-smb || $profile == mesa16 ]]
if [[ $profile == test15-smb ]]; then base=/root/work/w603e-next/rootfs; fi
pins=test15.sha256
gpu=libmali
if [[ $profile != mesa16 ]]; then krel=$(cat /root/work/rk612/build/include/config/kernel.release); fi
if [[ $profile == mesa16 ]]; then
    base=/root/work/w603e-mesa16/rootfs
    krel=$(cat /root/work/w603e-mesa16/build/include/config/kernel.release)
    pins=mesa16.sha256
    gpu=Mesa-Panfrost
fi
pack=$work/pack
checks=$work/checks
[[ $EUID == 0 && $work == /mnt/j/* && ! -e $pack/rootfs.img && ! -e $pack/update.img ]]
if [[ ${3:-} != --private ]]; then
    scope=()
    if [[ $profile == mesa16 ]]; then scope=(systemd-run -q --scope -p MemoryMax=3072M); fi
    exec "${scope[@]}" unshare --mount --propagation private bash "$here/build-rootfs.sh" "$work" "$profile" --private
fi
[[ $krel == 6.12.69-g470f9dccbdc4-dirty && -d $base/usr/lib/modules/$krel ]]
if findmnt -ln -o TARGET | grep -E "^$base(/|$)"; then echo 'Unmount the source rootfs first' >&2; exit 1; fi
if [[ $profile == mesa16 ]]; then
    [[ $(df --output=avail -k "$work" | tail -1) -gt 12000000 ]]
else
    [[ $(awk '/MemAvailable:/{print $2}' /proc/meminfo) -gt 8500000 ]]
fi
if [[ $profile == test15-smb ]]; then
    bash "$here/check-smb.sh" "$base"
    (cd "$base/usr/lib/modules/$krel/kernel" && sha256sum -c /root/work/w603e-next/modules.sha256)
fi
if [[ $profile == mesa16 ]]; then
    bash "$here/check-mesa.sh" "$base"
    bash "$here/check-smb.sh" "$base" mesa16
fi
mkdir -p "$pack" "$checks"
for n in MiniLoaderAll.bin uboot.img misc.img parameter.txt package-file; do
    [[ -e $pack/$n ]] || cp "$project/rockchip-firmware/$n" "$pack/"
    cmp "$pack/$n" "$project/rockchip-firmware/$n"
done
(cd "$project/out"; echo '31424a4e5b6c609ead4f9687e7c870e27750e47e005964b0a006bbbd59076ea4  w603e-kde-audio-v3.tar.gz' | sha256sum -c -)
if [[ $profile != power1 ]]; then
    python3 "$here/stage-test15.py" "$pack" "$profile" | tee "$checks/fit.log"
    (cd "$pack"; sha256sum -c "$here/$pins")
else
    (cd "$fit"; python3 verify.py) | tee "$checks/fit.log"
    (cd "$project/out"; echo 'c4e12cca908e4977388dc4d45b89167c47daab784cd139d96f56ccc370735f10  boot_rk612_kde_gamma_headset.img' | sha256sum -c -)
    cmp "$fit/boot.img" "$project/out/boot_rk612_kde_gamma_headset.img"
    for n in boot.img resource.img; do
        [[ -e $pack/$n ]] || cp "$fit/$n" "$pack/"
        cmp "$fit/$n" "$pack/$n"
    done
fi
T=$(mktemp -d /tmp/w603e-rc.XXXXXXXX)
scratch=
if [[ $profile == mesa16 ]]; then
    # Both large temporary files live on J:, not the WSL distro's C: VHD.
    scratch=$(mktemp "$work/stage.XXXXXXXX")
    truncate -s 5G "$scratch"
    mkfs.ext4 -q -m 0 -E lazy_itable_init=1,lazy_journal_init=1 "$scratch"
    mount -t ext4 -o loop,noatime "$scratch" "$T"
    chmod 0700 "$T"
else
    mount -t tmpfs -o mode=0700,size=9G tmpfs "$T"
fi
cleanup() {
    cd /
    if mountpoint -q "$T/check"; then umount "$T/check"; fi
    umount "$T" && rmdir "$T"
    if [[ -n $scratch ]]; then unlink "$scratch"; fi
}
trap cleanup EXIT
R=$T/root
mkdir "$R" "$T/check" "$T/audio"
(cd "$base" && shopt -s nullglob && sha256sum etc/{shadow,gshadow,machine-id,ssh/ssh_host_*} usr/local/sbin/w603e-growfs.sh) > "$T/source.sha256"
echo 'Staging fresh root tree (no mounted runtime directories, host keys or log contents)'
rsync -aHAXx --numeric-ids --exclude='/etc/ssh/ssh_host_*' --exclude='/root/.cache/' --exclude='/root/.ssh/' \
    --exclude='/root/.config/' --exclude='/tmp/*' --exclude='/run/*' --exclude='/var/tmp/*' --exclude='/var/log/*' \
    --exclude='/var/cache/apt/*.bin' --exclude='/var/cache/apt/archives/*.deb' --exclude='/var/backups/*' \
    --exclude='/etc/NetworkManager/system-connections/*' --exclude='/var/lib/NetworkManager/*' --exclude='/var/lib/bluetooth/*' \
    --exclude='/var/lib/systemd/random-seed' --exclude='/var/lib/systemd/coredump/*' --exclude='/var/lib/systemd/pstore/*' \
    --exclude='.*_history' --exclude='.ssh/' --exclude='authorized_keys*' \
    --exclude='/etc/apt/auth.conf*' --exclude='/var/lib/apt/lists/*' --exclude='/usr/bin/qemu-aarch64-static' \
    "$base/" "$R/"
cd "$R"
[[ $(pwd -P) == "$T/root" && -f etc/debian_version && -d home/w603e ]]
# Strip build credentials, even from backups. An empty machine-id asks systemd to
# generate a per-install identity without applying first-boot system presets.
rm -f etc/{shadow,gshadow,passwd,group,subuid,subgid}- etc/{machine-id,resolv.conf} var/lib/dbus/machine-id \
    etc/sudoers.d/90-w603e etc/rc[2345].d/S*ssh etc/systemd/system/{sshd.service,multi-user.target.wants/ssh.service,sockets.target.wants/ssh.socket} \
    usr/lib/modules/"$krel"/{build,source} var/cache/debconf/*-old
install -m 0444 /dev/null etc/machine-id
ln -s /etc/machine-id var/lib/dbus/machine-id
ln -s /run/NetworkManager/resolv.conf etc/resolv.conf
printf 'PermitRootLogin no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n' > etc/ssh/sshd_config.d/10-w603e.conf
install -d -m 0755 etc/systemd/system/{sshd-keygen.service.d,sddm.service.d}
# ssh.service.wants/sshd-keygen.service already exists. ssh-keygen -A only creates missing files.
cat > etc/systemd/system/sshd-keygen.service.d/10-w603e.conf <<'UNIT'
[Unit]
ConditionFirstBoot=
ConditionPathIsReadWrite=/etc/ssh
ConditionPathIsSymbolicLink=!/etc/ssh
UNIT
python3 - <<'PY'
from pathlib import Path
p=Path('etc/shadow')
rows=[line.split(':') for line in p.read_text().splitlines()]
assert {r[0] for r in rows} >= {'root','w603e'}
for r in rows:
    if r[0] in ('root','w603e'): r[1]='!'
    assert r[1] in ('!','!!','*','!*'), 'unexpected login in source rootfs: '+r[0]
p.write_text(''.join(':'.join(r)+'\n' for r in rows))
PY
# Overlay the post-RC1 PDM fix separately from the immutable v3 headset bundle.
overlay=$project/tools/kde-rootfs-overlay
bash "$here/display-rootfs.sh" install "$R"
bash "$here/hotkeys-rootfs.sh" install "$R"
if [[ $profile == mesa16 ]]; then
    bash "$here/sdio-r4.sh" install "$R" "$checks"
    bash "$here/../drm-mem/rootfs.sh" install "$R"
    bash "$here/../vaapi/rootfs.sh" install "$R" "$checks"
    bash "$here/../vlc/rootfs.sh" install "$R" "$checks"
    bash "$here/../chrome/rootfs.sh" install "$R" "$checks"
    bash "$here/memory-rootfs.sh" install "$R"
    bash "$here/flatpak-rootfs.sh" install "$R"
    bash "$here/../wiliwili/rootfs.sh" install "$R" "$checks"
    bash "$here/../smb/kio/rootfs.sh" install "$R"
    bash "$here/../smb/rootfs.sh" install "$R"
    # adduser/dpkg left fresh backup copies in this disposable staging tree.
    rm -f etc/{shadow,gshadow,passwd,group,subuid,subgid}- var/log/dpkg.log run/adduser var/cache/debconf/*-old
fi
# Existing development trees predate the migration from foot to Konsole.
for file in usr/share/applications/w603e-{terminal,network}.desktop; do
    install -Dm0644 "$overlay/$file" "$file"
done
(cd "$overlay" && sha256sum -c "$here/pdm.sha256")
while read -r digest f; do install -Dm0644 "$overlay/$f" "$f"; done < "$here/pdm.sha256"
bash "$here/../power-rootfs.sh" install "$R"
if [[ $profile != power1 ]]; then
    install -m 0755 "$here/../monitor-sc8886.py" usr/local/sbin/w603e-charge-monitor
fi
install -m 0755 "$here/w603e-first-login" usr/local/sbin/
install -m 0644 "$here/w603e-first-login.service" etc/systemd/system/
install -m 0600 /dev/null etc/w603e-setup-pending
printf '[Unit]\nRequires=w603e-first-login.service\nAfter=w603e-first-login.service\n' > etc/systemd/system/sddm.service.d/10-w603e-first-login.conf
install -m 0755 "$here/../kde-rootfs-overlay/usr/local/sbin/w603e-growfs.sh" usr/local/sbin/
# Use the target's numeric IDs, not the WSL host's account database.
uid() { awk -F: -v n="$1" '$1==n{print $3; found=1} END{exit !found}' etc/passwd; }
gid() { awk -F: -v n="$1" '$1==n{print $3; found=1} END{exit !found}' etc/group; }
fix() { local mode=$1 owner=$2; shift 2; chown "$owner" "$@"; chmod "$mode" "$@"; }
fix 0755 0:0 usr usr/local usr/local/bin usr/share usr/share/applications etc etc/systemd etc/xdg etc/xdg/autostart etc/X11 etc/X11/xorg.conf.d
fix 1777 0:0 tmp var/tmp
fix 0750 "$(uid w603e):$(gid w603e)" home/w603e
fix 0700 "$(uid w603e):$(gid w603e)" home/w603e/.config
fix 0750 "$(uid sddm):$(gid sddm)" var/lib/sddm
fix 0750 "0:$(gid polkitd)" etc/polkit-1/rules.d
fix 0640 "0:$(gid shadow)" etc/shadow etc/gshadow
fix 4755 0:0 usr/bin/{sudo,pkexec,su,passwd,chsh,chfn,newgrp,gpasswd,mount,umount,fusermount3} usr/lib/{polkit-1/polkit-agent-helper-1,openssh/ssh-keysign} opt/google/chrome/chrome-sandbox
fix 4754 "0:$(gid messagebus)" usr/lib/dbus-1.0/dbus-daemon-launch-helper
fix 2755 "0:$(gid shadow)" usr/bin/{chage,expiry} usr/sbin/unix_chkpwd
fix 2755 "0:$(gid tty)" usr/bin/wall
fix 2755 "0:$(gid crontab)" usr/bin/crontab
fix 1730 "0:$(gid crontab)" var/spool/cron/crontabs
fix 2775 "0:$(gid mail)" var/mail
install -d -m 0755 var/log/apt etc/apt/auth.conf.d
install -d -m 0700 var/log/private
install -d -m 2755 -g "$(gid systemd-journal)" var/log/journal
install -d -m 0700 -o "$(uid _apt)" -g 0 var/lib/apt/lists/partial var/cache/apt/archives/partial
for n in wtmp lastlog btmp; do install -m 0664 -g "$(gid utmp)" /dev/null "var/log/$n"; done
chmod 0660 var/log/btmp
chmod 0644 etc/systemd/system/w603e-*.service
# File content and activation checks. Keep them reusable on the mounted ext4.
tar -xzf "$project/out/w603e-kde-audio-v3.tar.gz" -C "$T/audio"
check_tree() (
    set -e
    cd "$1"
    [[ $(stat -c '%a:%u:%g' usr/bin/sudo) == 4755:0:0 && $(stat -c '%a:%u:%g' etc/shadow) == 640:0:42 ]]
    [[ $(stat -c '%a:%u:%g' var/lib/sddm) == 750:103:107 && $(stat -c '%a:%u:%g' usr/lib/dbus-1.0/dbus-daemon-launch-helper) == 4754:0:991 ]]
    [[ $(stat -c '%a:%u:%g' home/w603e) == 750:1000:1000 && $(stat -c '%a:%u:%g' opt/google/chrome/chrome-sandbox) == 4755:0:0 ]]
    [[ -f etc/machine-id && ! -s etc/machine-id && $(readlink var/lib/dbus/machine-id) == /etc/machine-id ]]
    [[ $(readlink etc/resolv.conf) == /run/NetworkManager/resolv.conf && -f etc/w603e-setup-pending ]]
    [[ ! -e etc/sudoers.d/90-w603e && ! -e etc/shadow- && ! -e etc/gshadow- && ! -L etc/systemd/system/multi-user.target.wants/ssh.service ]]
    [[ -z $(find . -type f \( -name 'ssh_host_*' -o -name 'authorized_keys*' -o -name '*.nmconnection' -o -name '.*_history' \) -print -quit) ]]
    [[ -z $(find . \( -type d -o -type f \) -perm -0002 ! -path './tmp' ! -path './var/tmp' -print -quit) ]]
    awk -F: '$2 !~ /^(!|!!|\*|!\*)$/{exit 1}' etc/shadow
    grep -q '^sudo:.*:w603e$' etc/group
    grep -q '^/dev/mmcblk0p5 / ext4 ' etc/fstab
    grep -q '^Requires=w603e-first-login.service' etc/systemd/system/sddm.service.d/10-w603e-first-login.conf
    for n in usr/bin/{sddm,kwin_wayland,passwd} usr/local/sbin/{w603e-first-login,w603e-gamma-check,w603e-growfs.sh} usr/local/bin/w603e-display usr/sbin/resize2fs; do [[ -x $n ]]; done
    for n in usr/share/wayland-sessions/plasma.desktop usr/local/lib/libw603e-drmfix.so usr/lib/firmware/mediatek/{mt7663_patch_e2_hdr.bin,mt7663_n9_v3.bin} usr/lib/modules/"$krel"/modules.dep usr/share/alsa/ucm2/common/pcm/split.conf; do [[ -s $n ]]; done
    for n in w603e-growfs w603e-usb-recover w603e-usb-host w603e-sbs-notify NetworkManager; do [[ -L etc/systemd/system/multi-user.target.wants/$n.service ]]; done
    [[ -L etc/systemd/system/sysinit.target.wants/w603e-x11-socket.service && $(readlink etc/systemd/system/display-manager.service) == /usr/lib/systemd/system/sddm.service ]]
    [[ ! -e etc/xdg/autostart/w603e-output-fix.desktop && ! -e usr/local/bin/w603e-output-fix.py && ! -e usr/bin/qemu-aarch64-static ]]
    if [[ $profile == mesa16 ]]; then
        [[ -d usr/local/lib/w603e-vlc && -d usr/local/lib/w603e-chrome && ! -e usr/sbin/policy-rc.d && ! -e tmp/flatpack16 ]]
        bash "$here/check-mesa.sh" "$1" --staged
        bash "$here/memory-rootfs.sh" check "$1"
        bash "$here/flatpak-rootfs.sh" check "$1"
        bash "$here/../wiliwili/rootfs.sh" check "$1"
        bash "$here/../smb/kio/rootfs.sh" check "$1"
        bash "$here/../smb/rootfs.sh" check "$1"
        bash "$here/../drm-mem/rootfs.sh" check "$1"
        bash "$here/check-smb.sh" "$1" mesa16 r4
    else
        for n in libEGL.so.1 libGLESv2.so.2 libgbm.so.1; do f=usr/lib/aarch64-linux-gnu/$n; [[ -s $f && $(readlink "$f") == mali/libmali-* ]]; done
    fi
    [[ -z $(getcap usr/bin/kwin_wayland) ]]
    drop=etc/systemd/user/plasma-kwin_wayland.service.d/10-es.conf
    grep -q 'KWIN_USE_BUFFER_AGE=0' "$drop"
    grep -q 'LD_PRELOAD=/usr/local/lib/libw603e-drmfix.so' "$drop"
    for n in mt7663s btmtksdio btmtk; do [[ $(modinfo -b . -k "$krel" -F vermagic "$n") == "$krel "* ]]; done
    n=0
    while read -r f; do cmp "$f" "$T/audio/$f"; [[ $(stat -c '%a:%u:%g' "$f") == 644:0:0 ]]; ((++n)); done < "$fit/files"
    [[ $n == 5 ]]
    sha256sum -c "$here/pdm.sha256"
    while read -r digest f; do [[ $(stat -c '%a:%u:%g' "$f") == 644:0:0 ]]; done < "$here/pdm.sha256"
    bash "$here/../power-rootfs.sh" check "$1"
    bash "$here/check-terminals.sh" "$1"
    bash "$here/display-rootfs.sh" check "$1"
    bash "$here/hotkeys-rootfs.sh" check "$1"
    if [[ $profile != power1 ]]; then
        cmp "$here/../monitor-sc8886.py" usr/local/sbin/w603e-charge-monitor
        [[ -x usr/local/sbin/w603e-charge-monitor ]]
    fi
    if [[ $profile == test15-smb ]]; then
        bash "$here/check-smb.sh" "$1"
        (cd "usr/lib/modules/$krel/kernel" && sha256sum -c /root/work/w603e-next/modules.sha256)
    fi
    cmp usr/local/sbin/w603e-first-login "$here/w603e-first-login"
    cmp usr/local/sbin/w603e-growfs.sh "$here/../kde-rootfs-overlay/usr/local/sbin/w603e-growfs.sh"
    echo "PASS $1: identity, accounts, permissions, KDE/$gpu, v3 audio + PDM, firmware, modules, services"
)
check_tree "$R"
sh -n usr/local/sbin/w603e-growfs.sh
sh -n usr/local/sbin/w603e-first-login
chroot . /usr/sbin/visudo -c
chroot . /usr/bin/dpkg --audit > "$checks/dpkg-audit.log"
[[ ! -s $checks/dpkg-audit.log ]]
chroot . /usr/bin/dpkg-query -W -f='${binary:Package}\t${Version}\t${Architecture}\t${db:Status-Status}\n' > "$checks/packages.tsv"
systemd-analyze --root="$R" --man=no --generators=no verify w603e-first-login.service sddm.service w603e-growfs.service w603e-usb-host.service w603e-sbs-notify.service upower.service systemd-suspend.service sshd-keygen.service > "$checks/systemd.log" 2>&1 || { cat "$checks/systemd.log"; exit 1; }
for n in ssh.service ssh.socket; do [[ $(systemctl --root="$R" is-enabled "$n" 2>/dev/null || :) == disabled ]]; done
used=$(du -sm . | cut -f1)
size=$(( (used + 2048 + 63) / 64 * 64 ))
img=$T/rootfs.img
if [[ $profile == mesa16 ]]; then img=$(mktemp "$work/rootfs.XXXXXXXX"); fi
echo "Creating ext4: ${used} MiB staged, ${size} MiB allocated"
truncate -s "${size}M" "$img"
mkfs.ext4 -F -q -L rootfs -E lazy_itable_init=0,lazy_journal_init=0 -d "$R" "$img"
e2fsck -fn "$img" 2>&1 | tee "$checks/e2fsck.log"
dumpe2fs -h "$img" > "$checks/ext4.txt" 2>/dev/null
mount -t ext4 -o ro,noload,loop "$img" "$T/check"
check_tree "$T/check"
# Compare file contents, symlink destinations, ownership and modes, ignoring only ext4's lost+found.
rsync -aHncx --numeric-ids --delete --exclude='/lost+found' --itemize-changes "$R/" "$T/check/" > "$checks/ext4-diff.log"
if grep -Fvx '.d..t...... ./' "$checks/ext4-diff.log"; then exit 1; fi
umount "$T/check"
# Run tests on the now disposable source copy, NOT the immutable release image.
python3 "$here/test-first-login.py" "$R"
(cd "$base" && sha256sum -c "$T/source.sha256" >/dev/null)
echo 'PASS source identities and build files unchanged'
sha256sum "$img" | cut -d' ' -f1 > "$checks/rootfs.sha256"
if [[ $profile == mesa16 ]]; then
    mv -n "$img" "$pack/rootfs.img"
else
    cp --sparse=never --no-clobber "$img" "$pack/rootfs.img"
fi
echo "$(cat "$checks/rootfs.sha256")  $pack/rootfs.img" | sha256sum -c -
echo 'ROOTFS_RELEASE_OK'
