#!/bin/bash
# Only the out-of-tree #16 compiler intermediates. Keep config, Image, DTB,
# modules, System.map, build tools and the #15 vmlinux.o used by prepare-smb.
set -Eeuo pipefail
D=/root/work/w603e-mesa16
b=$D/build
[[ $EUID == 0 && $(realpath -e "$b") == "$b" && $(readlink -f "$b/source") == "$D/kernel" ]]
[[ -f $b/.config && -f $b/arch/arm64/boot/Image && -f $b/Module.symvers ]]
grep -Fq '#16 SMP' "$b/include/generated/utsversion.h"
if findmnt -rn -o TARGET | grep -E "^$b(/|$)"; then exit 1; fi
if pgrep -x 'make|cc1|cc1plus|ld.lld' >/dev/null; then echo 'Build running, skipping cleanup' >&2; exit 1; fi
cd "$b"
find . -xdev -type f \( -name '*.o' -o -name '*.o.cmd' -o -name '*.a' -o -name '*.a.cmd' -o -name '*.o.d' -o -path './vmlinux' \) -delete
echo 'Cleaned #16 compiler objects; kept release inputs.'
