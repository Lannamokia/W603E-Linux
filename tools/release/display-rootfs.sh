#!/bin/bash
# Copy display defaults into old development trees as well as new releases.
set -euo pipefail
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
overlay=$(cd "$(dirname "$0")/../kde-rootfs-overlay" && pwd -P)
[[ $mode == install || $mode == check ]]
[[ $root != / && $root != "$overlay" && -f $root/etc/debian_version ]]
cd "$root"
[[ -x usr/bin/kscreen-doctor && -x usr/bin/python3 ]]
# User files take priority over the XDG defaults. Never delete a local setup.
for file in {home/w603e,etc/skel}/.config/kwinoutputconfig.json; do
    if [[ -e $file || -L $file ]]; then echo "Personal display config in image: $file" >&2; exit 1; fi
done
osd=usr/local/libexec/w603e-kscreen-osd
plugin=usr/local/lib/w603e/qt6/plugins/plasma/applets/org.kde.kscreen.so
for file in etc/xdg/{kwinoutputconfig.json,autostart/w603e-display-autostart.desktop} usr/local/{bin/w603e-display,sbin/w603e-lid.py} \
    etc/systemd/user/plasma-{kscreen-osd,plasmashell}.service.d/60-w603e-mirror.conf \
    "$osd" "$plugin" usr/share/applications/w603e-display-mirror.desktop; do
    perm=644; if [[ $file == usr/local/bin/* || $file == usr/local/sbin/* || $file == "$osd" ]]; then perm=755; fi
    [[ ! -L $file ]]
    if [[ $mode == install ]]; then install -Dm"$perm" "$overlay/$file" "$file"; fi
    cmp "$overlay/$file" "$file"
    [[ $(stat -c '%a:%u:%g' "$file") == "$perm:0:0" ]]
done
bash -n usr/local/bin/w603e-display
for file in "$osd" "$plugin"; do
    LC_ALL=C readelf -h "$file" | grep -E 'Machine: +AArch64' >/dev/null
    chroot . /usr/bin/ldd -r "/$file" | awk '/not found|undefined symbol/{print;failed=1} END {exit failed}'
done
grep -Fxq "ExecStart=/$osd" etc/systemd/user/plasma-kscreen-osd.service.d/60-w603e-mirror.conf
grep -Fxq 'Environment=QT_PLUGIN_PATH=/usr/local/lib/w603e/qt6/plugins' etc/systemd/user/plasma-plasmashell.service.d/60-w603e-mirror.conf
echo 'PASS: ARM64 KScreen mirror OSD and tray applet, resolved runtime dependencies'
python3 - <<'PY'
import json
with open('etc/xdg/kwinoutputconfig.json') as f:
    config = {item['name']: item['data'] for item in json.load(f)}
assert config == {'outputs': [{'connectorName': 'eDP-1', 'scale': 1.25}], 'setups': []}
PY
echo 'PASS: KDE eDP-1 default 125%, no personal output configuration in image'
