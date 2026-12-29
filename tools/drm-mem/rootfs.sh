#!/bin/bash
# Install only in the mesa16 staging tree, not in shared roots or the host.
set -euo pipefail
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && ( $mode == install || $mode == check ) ]]
cd "$root"
[[ -x usr/bin/Xwayland && -f usr/lib/aarch64-linux-gnu/libgallium-26.1.6-1~bpo13+1.so ]]
lib=usr/local/lib/libw603e-prime-close.so
launcher=usr/local/bin/Xwayland
[[ ! -L $lib && ! -L $launcher ]]
tmp=$(mktemp -d /tmp/w603e-prime-build.XXXXXXXX)
trap 'rm -f "$tmp/libw603e-prime-close.so"; rmdir "$tmp"' EXIT
bash "$here/build.sh" "$tmp"
if [[ $mode == install ]]; then
    install -m 0644 "$tmp/libw603e-prime-close.so" "$lib"
    install -m 0755 "$here/Xwayland" "$launcher"
fi
cmp "$here/Xwayland" "$launcher"
cmp "$tmp/libw603e-prime-close.so" "$lib"
[[ $(stat -c '%a:%u:%g' "$lib") == 644:0:0 && $(stat -c '%a:%u:%g' "$launcher") == 755:0:0 ]]
sh -n "$launcher"
readelf -h "$lib" | grep -q 'AArch64'
version=$(chroot . /usr/bin/env LD_BIND_NOW=1 LD_PRELOAD=/usr/local/lib/libw603e-drmfix.so "/$launcher" -version 2>&1)
[[ $version == *'Xwayland Version'* && $version != *'cannot be preloaded'* ]]
echo 'PASS: Xwayland scoped PRIME close shim + original KWin drmfix'
