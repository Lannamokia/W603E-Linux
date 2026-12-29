#!/bin/bash
# Preserve the old desktop IDs for pinned entries, but never launch Niri's foot.
set -euo pipefail
R=$(realpath -e "${1:?offline rootfs}")
[[ $R != / && -x $R/usr/bin/konsole && -x $R/usr/bin/nmtui ]]
apps=$R/usr/share/applications
overlay=$(cd "$(dirname "$0")/../kde-rootfs-overlay/usr/share/applications" && pwd -P)
for id in w603e-terminal w603e-network; do
    file=$id.desktop
    cmp "$overlay/$file" "$apps/$file"
    [[ $(stat -c '%a:%u:%g' "$apps/$file") == 644:0:0 ]]
    chroot "$R" /usr/bin/desktop-file-validate "/usr/share/applications/$file"
done
grep -Fxq 'Exec=konsole' "$apps/w603e-terminal.desktop"
grep -Fxq 'Exec=konsole -e nmtui' "$apps/w603e-network.desktop"
if grep -EH '^(Exec|TryExec)=([^ ]*/)?foot(client)?([[:space:]]|$)' "$apps"/w603e-*.desktop; then exit 1; fi
echo 'PASS: KDE terminal and NetworkManager launchers use Konsole'
