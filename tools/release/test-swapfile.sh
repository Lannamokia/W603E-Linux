#!/bin/bash
# Run only in a disposable overlay. Never call swapon: replace the target binary
# in the overlay with a recorder, mock eMMC/disk space, use sparse tmpfs files.
set -Eeuo pipefail
trap 'echo "Swap test failed: $LINENO $BASH_COMMAND" >&2' ERR
R=$(realpath -e "${1:?throwaway overlay}")
[[ $R == /tmp/w603e-rc.*/root && $(findmnt -n -o FSTYPE --mountpoint "$R") == overlay ]]
cd "$R"
[[ ! -e swapfile && ! -L swapfile && ! -e proc/swaps && ! -L proc/swaps ]] && ! mountpoint -q proc || exit 1
stub() {
    [[ -f $1 && ! -L $1 ]]
    printf '#!/bin/sh\n%s\n' "$2" > "$1"
    chmod 0755 "$1"
}
stub usr/sbin/swapon 'echo "$*" >> /tmp/swapon.log'
stub usr/bin/findmnt 'case "$3" in FSTYPE) echo ext4;; SOURCE) echo /dev/mmcblk0p5;; *) exit 1;; esac'
stub usr/bin/df 'cat /tmp/diskspace'
stub usr/bin/fallocate 'truncate -s "$2" "$3"'
: > proc/swaps
run() { chroot . /usr/bin/env PATH=/usr/sbin:/usr/bin /usr/local/sbin/w603e-swapfile; }
echo 1073741824 > tmp/diskspace
run
[[ ! -e swapfile && ! -e tmp/swapon.log ]]
echo 10737418240 > tmp/diskspace
ln -s /tmp/absent swapfile
if run; then exit 1; fi
[[ -L swapfile && ! -e tmp/absent ]]
unlink swapfile
printf 'not swap' > swapfile
if run; then exit 1; fi
[[ $(cat swapfile) == 'not swap' && ! -e tmp/swapon.log ]]
unlink swapfile
run
[[ $(cat tmp/swapon.log) == '-p 10 /swapfile' ]]
[[ $(stat -c '%a:%u:%g:%s' swapfile) == 600:0:0:2684354560 ]]
echo '/swapfile file 2621436 0 10' > proc/swaps
run
[[ $(wc -l < tmp/swapon.log) == 1 ]]
: > proc/swaps
chmod 0644 swapfile
if run; then exit 1; fi
chmod 0600 swapfile
truncate -s 0 swapfile
truncate -s 2684354560 swapfile
if run; then exit 1; fi
[[ $(wc -l < tmp/swapon.log) == 1 ]]
echo 'PASS: ARM64 swap startup (mock eMMC, sparse file, mock swapon), low space, symlink, wrong size/mode/type and active swap'
