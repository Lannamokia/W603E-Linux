#!/bin/bash
# W603E V2: use the kernel HID keymap and Plasma's own global shortcuts.
set -euo pipefail
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
overlay=$(cd "$(dirname "$0")/../kde-rootfs-overlay" && pwd -P)
[[ $mode == install || $mode == check ]]
[[ $root != / && $root != "$overlay" && -f $root/etc/debian_version ]]
cd "$root"
rule=etc/udev/rules.d/61-w603e-hotkeys.rules
app=usr/share/applications/w603e-battery.desktop
script=usr/local/bin/w603e-battery
for file in "$rule" "$app" "$script"; do
    perm=644; if [[ $file == "$script" ]]; then perm=755; fi
    [[ ! -L $file ]]
    if [[ $mode == install ]]; then install -Dm"$perm" "$overlay/$file" "$file"; fi
    cmp "$overlay/$file" "$file"
    [[ $(stat -c '%a:%u:%g' "$file") == "$perm:0:0" ]]
done
[[ -x usr/bin/busctl && -x usr/bin/systemsettings && -x usr/bin/dbus-send ]]
sh -n "$script"
chroot . /usr/bin/udevadm verify --no-summary "/$rule"
chroot . /usr/bin/desktop-file-validate "/$app"
grep -Fxq 'X-KDE-Shortcuts=Tools' usr/share/kglobalaccel/systemsettings.desktop
grep -Eq '^X-KDE-Shortcuts=Display(,|$)' usr/share/kglobalaccel/org.kde.kscreen.desktop
grep -Fxq 'X-KDE-Shortcuts=Launch (1)' "$app"
for entry in c0186=reserved c0187=config c0188=prog1 c0190=switchvideomode c018c=config; do
    grep -Fq "ENV{KEYBOARD_KEY_${entry%=*}}=\"${entry#*=}\"" "$rule"
done
echo 'PASS: ITE 048d:8910 Consumer Control, KDE Settings / battery OSD / Display'
