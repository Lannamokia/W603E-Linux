#!/bin/bash
# Only for an ephemeral x86-64 runner. No credentials or network inside the build.
set -Eeuo pipefail
trap 'echo "Build failed: $LINENO: $BASH_COMMAND" >&2' ERR
[[ -f /.dockerenv && $PWD == /project && $EUID == 0 && -d /export && ! -e /root/work ]]
[[ ${STEM:?} =~ ^W603E-V2-[A-Za-z0-9._+-]+$ && ${COMMIT:?} =~ ^[0-9a-f]{40}$ ]]
for dir in configs inputs patches rockchip-firmware; do ln -s "/src/$dir"; done
# Resolve all script-relative paths against this disposable project, not the read-only checkout.
cp -a /src/ci /src/tools .
reg=/proc/sys/fs/binfmt_misc
mountpoint -q "$reg" || mount -t binfmt_misc binfmt_misc "$reg"
if [[ ! -e $reg/qemu-aarch64 ]]; then
    cat /usr/lib/binfmt.d/qemu-aarch64.conf > "$reg/register"
    trap 'echo -1 > /proc/sys/fs/binfmt_misc/qemu-aarch64' EXIT
fi
grep -E '^flags: .*F' "$reg/qemu-aarch64"
# Qt moc is executed through QEMU from the temporary KIO build tree.
mount -t tmpfs -o size=1G,mode=1777,nosuid,nodev tmpfs /dev/shm
work=/mnt/j/build
mkdir "$work"
df -h /mnt/j
bash ci/prepare.sh
unshare --mount --propagation private bash tools/release/build-rootfs.sh "$work" mesa16 --private
# Wine runs only the pinned Rockchip packers; unpack both layers independently.
xvfb-run -a bash ci/pack.sh "$work"
unshare --mount --propagation private bash tools/release/validate-extracted.sh "$work" mesa16
bash ci/archive.sh "$work" /export
