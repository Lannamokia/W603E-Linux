#!/bin/bash
# Offline installation into a disposable Mesa root only. Do not point at the base rootfs.
set -euo pipefail
mode=${1:?install or check}
root=$(realpath -e "${2:?staging directory}")
here=$(cd "$(dirname "$0")" && pwd -P)
cache=${SMB_CACHE:-/mnt/j/w603e-build-cache/mesa16/smb}
[[ $EUID == 0 && $root != / && $root != /root/work/w603e-mesa16/rootfs && -f $root/etc/debian_version ]]
[[ $mode == install || $mode == check ]]
cd "$root"
id=w603e-smb-connect
if [[ $mode == install ]]; then
    deb=gvfs-fuse_1.57.2-2+deb13u1_arm64.deb
    [[ ! -e usr/bin/$id && ! -e usr/libexec/gvfsd-fuse && ! -e usr/share/applications/$id.desktop ]]
    [[ $(chroot . dpkg-query -W -f='${Version}' gvfs) == 1.57.2-2+deb13u1 ]]
    tmp=$(mktemp -d tmp/smb-connect.XXXXXXXX)
    trap 'rm -f -- "$tmp"/*.deb; rmdir -- "$tmp"' EXIT
    install -m644 "$cache/$deb" "$tmp/"
    echo "2f21549da0bfa7a962498fe8abf68bb50c09077e62ddf8141772e3bd30ea33a4  $tmp/$deb" | sha256sum --quiet -c -
    bash "$here/build-deb.sh" "$root/$tmp"
    unshare -n chroot . /usr/bin/env LC_ALL=C DEBIAN_FRONTEND=noninteractive dpkg -i "/$tmp/$deb" "/$tmp/${id}_1.0-1_all.deb"
fi
for pkg in gvfs-backends gvfs-fuse python3-gi gir1.2-gtk-3.0 dolphin "$id"; do
    [[ $(chroot . dpkg-query -W -f='${db:Status-Status}' "$pkg") == installed ]]
done
[[ -x usr/bin/$id && -x usr/libexec/gvfsd-fuse && -x usr/libexec/gvfsd-smb ]]
cmp "$here/$id" "usr/bin/$id"
cmp "$here/$id.desktop" "usr/share/applications/$id.desktop"
chroot . /usr/bin/desktop-file-validate "/usr/share/applications/$id.desktop"
# History tests need writable storage even when validating a read-only image.
# Only this child sees the tmpfs; the image's /tmp remains unchanged.
[[ -d tmp && ! -L tmp ]]
unshare --mount --propagation private bash -ec '
    mount -t tmpfs -o mode=1777,size=8M,nosuid,nodev,noexec tmpfs tmp
    exec chroot --userspec=1000:1000 . /usr/bin/env HOME=/home/w603e LC_ALL=C.UTF-8 /usr/bin/python3 -IB - "$1"
' _ "/usr/bin/$id" < "$here/test.py"
[[ ! -e home/w603e/.config/w603e-smb && ! -e etc/skel/.config/w603e-smb ]]
echo 'PASS: SMB account launcher, Dolphin, GTK and GVfs FUSE; clean user settings'
