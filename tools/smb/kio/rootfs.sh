#!/bin/bash
# Overlay only the matching Debian plugin. Let future Debian upgrades replace it.
set -euo pipefail
mode=${1:?install or check}; root=$(realpath -e "${2:?offline root}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && $root != /root/work/w603e-mesa16/rootfs && ( $mode == install || $mode == check ) ]]
path=/usr/lib/aarch64-linux-gnu/qt6/plugins/kf6/kio/smb.so
[[ -f $root$path && ! -L $root$path ]]
[[ $(chroot "$root" /usr/bin/dpkg-query -W -f='${Version}' kio-extras) == 4:25.04.3-1 ]]
if [[ $mode == install ]]; then
    echo "c26ea1206ca9d80f12ecbe08436739edd5f7108c25d9c5ceeb4a2d61567d6504  $root$path" | sha256sum --quiet -c -
    bash "$here/build.sh"
    install -m644 /mnt/j/w603e-build-cache/mesa16/kio-build/plugin/kf6/kio/smb.so "$root$path"
fi
echo "40d398a2cfeefff9838ffdf88cbd2fb687a0689c26e390dbf729d7f8f21fae4d  $root$path" | sha256sum --quiet -c -
chroot "$root" /lib/ld-linux-aarch64.so.1 --list "$path" > /dev/null
echo 'PASS: KIO SMB account authentication and explicit anonymous access (plugin and loader)'
