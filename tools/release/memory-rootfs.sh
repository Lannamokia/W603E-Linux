#!/bin/bash
set -Eeuo pipefail
trap 'echo "Memory policy failed: $LINENO $BASH_COMMAND" >&2' ERR
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && ( $mode == install || $mode == check ) ]]
cd "$root"
unit=etc/systemd/system/w603e-swapfile.service
cmd=usr/local/sbin/w603e-swapfile
sys=etc/sysctl.d/99-w603e-reclaim.conf
wants=etc/systemd/system/multi-user.target.wants
[[ -L $wants/w603e-growfs.service && ! -e swapfile && ! -L swapfile ]]
if grep -Eq '^[[:space:]]*/swapfile[[:space:]]' etc/fstab; then exit 1; fi
if [[ $mode == install ]]; then
    install -m 0755 "$here/${cmd##*/}" "$cmd"
    for f in "$unit" "$sys"; do install -m 0644 "$here/${f##*/}" "$f"; done
    ln -s ../w603e-swapfile.service "$wants/w603e-swapfile.service"
fi
for f in "$cmd" "$unit" "$sys"; do cmp "$here/${f##*/}" "$f"; done
[[ $(stat -c '%a:%u:%g' "$cmd") == 755:0:0 ]]
for f in usr/sbin/{blkid,mkswap,swapon} usr/bin/{findmnt,mktemp,fallocate,mv,stat,df}; do [[ -x $f ]]; done
for line in '[zram0]' 'zram-size = 1536' 'compression-algorithm = zstd' 'swap-priority = 100' 'fs-type = swap'; do
    grep -Fxq "$line" etc/systemd/zram-generator.conf
done
[[ -x usr/lib/systemd/system-generators/zram-generator ]]
chroot . /bin/sh -n "/$cmd"
[[ $(systemctl --root="$root" is-enabled w603e-swapfile.service) == enabled ]]
systemd-analyze --root="$root" --man=no --generators=no verify w603e-swapfile.service w603e-growfs.service
echo 'PASS: zstd zram 1536 MiB + post-growfs swap 2560 MiB, priorities 100/10, reclaim 135/70'
