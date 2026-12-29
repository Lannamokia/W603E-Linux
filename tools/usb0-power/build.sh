#!/bin/bash
# Rebuild the two independent board quirks, not the #14 kernel/FIT. Use a Linux build directory.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
k=${KERNEL_SRC:-/root/work/rk612/kernel}
b=${KERNEL_BUILD:-/root/work/rk612/build}
[[ $(cat "$b/include/config/kernel.release") == 6.12.69-g470f9dccbdc4-dirty ]]
grep -Fxq '#define UTS_VERSION "#14 SMP Mon Dec 28 21:42:34 CST 2026"' "$b/include/generated/utsversion.h"
t=$(mktemp -d); trap 'rm -f "$t"/{*.o,*.ko,*.mod,*.mod.c,*.cmd,.*.cmd,.module-common.o,modules.order,Module.symvers,Makefile,w603e_usb0_power.c,w603e_sbs_notify.c}; rmdir "$t"' EXIT
cp "$here"/{Makefile,w603e_usb0_power.c,w603e_sbs_notify.c} "$t/"
make -s -C "$k" O="$b" M="$t" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- W=1 modules
usb=${1:-$here/../kde-rootfs-overlay/usr/local/lib/w603e/w603e_usb0_power.ko}
sbs=${2:-$(dirname "$usb")/w603e_sbs_notify.ko}
for mod in w603e_usb0_power w603e_sbs_notify; do
    aarch64-linux-gnu-strip --strip-debug --remove-section=.note.gnu.build-id "$t/$mod.ko"
    modinfo -F vermagic "$t/$mod.ko"
done
install -Dm0644 "$t/w603e_usb0_power.ko" "$usb"
install -Dm0644 "$t/w603e_sbs_notify.ko" "$sbs"
