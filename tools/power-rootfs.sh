#!/bin/bash
# Install or verify the #14 power policy in an OFFLINE W603E image only.
set -euo pipefail
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
overlay=$(cd "$(dirname "$0")/kde-rootfs-overlay" && pwd -P)
[[ $mode == install || $mode == check ]]
[[ $root != / && $root != "$overlay" && -f $root/etc/debian_version ]]
cd "$root"
grep -q '^w603e:x:1000:1000:' etc/passwd
[[ -x usr/sbin/insmod && -f usr/lib/systemd/user/plasma-powerdevil.service ]]
# Never unlink arbitrary local overrides or follow an absolute link into the host.
retire_link() {
    local path=$1 target=$2
    if [[ -L $path && $mode == install && $(readlink "$path") == "$target" ]]; then
        unlink "$path"
    fi
    if [[ -e $path || -L $path ]]; then
        echo "Unexpected or obsolete override: $root/$path" >&2
        exit 1
    fi
}
wants=etc/systemd/system/multi-user.target.wants
for unit in {sleep,suspend,hibernate,hybrid-sleep}.target systemd-{suspend,hibernate,hybrid-sleep,suspend-then-hibernate}.service; do
    [[ -f usr/lib/systemd/system/$unit ]]
    retire_link "etc/systemd/system/$unit" /dev/null
done
retire_link etc/systemd/user/plasma-powerdevil.service /dev/null
retire_link "$wants/w603e-lid.service" /etc/systemd/system/w603e-lid.service

sync_file() {
    local path=$1 perm=$2 owner=${3:-0:0}
    [[ -s $overlay/$path && ! -L $path ]]
    if [[ $mode == install ]]; then
        install -D -o "${owner%:*}" -g "${owner#*:}" -m "$perm" "$overlay/$path" "$path"
    fi
    cmp "$overlay/$path" "$path"
    [[ $(stat -c '%a:%u:%g' "$path") == "$perm:$owner" ]]
}
if [[ $mode == install ]]; then
    install -d -m 0755 usr/local/lib/w603e etc/systemd/system/upower.service.d "$wants"
fi
[[ $(stat -c '%a:%u:%g' usr/local/lib/w603e) == 755:0:0 ]]
for f in etc/systemd/{logind,sleep}.conf.d/10-w603e.conf etc/systemd/system/upower.service.d/30-w603e-gauge.conf \
         usr/local/lib/w603e/{w603e_usb0_power,w603e_sbs_notify}.ko etc/skel/.config/kscreenlockerrc; do
    sync_file "$f" 644
done
sync_file home/w603e/.config/kscreenlockerrc 600 1000:1000
sync_file usr/local/sbin/w603e-usb-host 755
sync_file usr/local/sbin/w603e-reboot-loader 755
for unit in w603e-usb-host.service w603e-sbs-notify.service; do
    sync_file "etc/systemd/system/$unit" 644
    if [[ $mode == install && ! -L $wants/$unit && ! -e $wants/$unit ]]; then
        ln -s "/etc/systemd/system/$unit" "$wants/$unit"
    fi
    [[ $(readlink "$wants/$unit") == "/etc/systemd/system/$unit" ]]
done
for mod in w603e_usb0_power w603e_sbs_notify; do
    [[ $(modinfo -F vermagic "usr/local/lib/w603e/$mod.ko") == '6.12.69-g470f9dccbdc4-dirty SMP mod_unload aarch64'* ]]
done
grep -Fxq 'HandleLidSwitch=suspend' etc/systemd/logind.conf.d/10-w603e.conf
grep -Fxq 'HandleLidSwitchDocked=ignore' etc/systemd/logind.conf.d/10-w603e.conf
grep -Fxq 'MemorySleepMode=deep' etc/systemd/sleep.conf.d/10-w603e.conf
for cfg in {etc/skel,home/w603e}/.config/kscreenlockerrc; do
    for key in Autolock=true LockOnResume=true RequirePassword=true LockGrace=0; do grep -Fxq "$key" "$cfg"; done
done
echo "PASS $root: USB power, SBS notifications, single gauge, suspend and lock policy"
