#!/bin/bash
# Build everything from the SC8886 worktree (including untracked board files).
set -Eeuo pipefail
export LC_ALL=C ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- TZ=Asia/Shanghai
export KBUILD_BUILD_VERSION=16 KBUILD_BUILD_TIMESTAMP='Tue Dec 29 02:56:00 CST 2026'
unset LOCALVERSION KBUILD_MODPOST_WARN
here=$(cd "$(dirname "$0")" && pwd -P)
base=/root/work/w603e-sc-port.Bmr9RolE
D=/root/work/w603e-mesa16
# FIT images belong on the host, not in Debian's dynamically growing VHDX.
fit=/mnt/j/w603e-build-cache/mesa16/fit
mountpoint -q /mnt/j && [[ $(realpath -m "$fit") == "$fit" ]] || exit 1
mkdir -p "$D/build" "$fit"
if [[ ! -e $D/fit && ! -L $D/fit ]]; then ln -s "$fit" "$D/fit"; fi
[[ -L $D/fit && $(realpath -e "$D/fit") == "$fit" ]] || { echo 'Check existing FIT directory before migrating it to J:' >&2; exit 1; }
if [[ ! -e $D/kernel ]]; then cp -a "$base/kernel" "$D/"; fi
cd "$D/kernel"
[[ $(git rev-parse --short=12 HEAD) == 470f9dccbdc4 ]]
dts=arch/arm64/boot/dts/rockchip/rk3568-w603e-linux.dts
cat "$base/kernel/$dts" "$here/gpu-mesa16.dtsi" > "$dts"
b=$D/build
cp /root/work/w603e-next/build/.config "$b/.config"
scripts/config --file "$b/.config" -d MALI400 -d MALI_MIDGARD -d MALI_BIFROST -d MALI_VALHALL -d DRM_IGNORE_IOTCL_PERMIT -e DRM_PANFROST
build() { make O="$b" -j"${JOBS:-10}" "$@"; }
build olddefconfig
scripts/diffconfig "$base/build/.config" "$b/.config" | tee "$D/config.diff"
for k in DRM_PANFROST=y DRM_ROCKCHIP=y CIFS=m NETFS_SUPPORT=m NLS_UCS2_UTILS=m SMBFS=m CIFS_XATTR=y CIFS_UPCALL=y CIFS_DFS_UPCALL=y; do grep -Fxq "CONFIG_$k" "$b/.config"; done
if grep -E '^CONFIG_(MALI[^=]*|DRM_IGNORE_IOTCL_PERMIT|CIFS_ALLOW_INSECURE_LEGACY|SMB_SERVER)=[ym]' "$b/.config"; then exit 1; fi
build rockchip/rk3568-w603e-linux.dtb Image modules
[[ $(cat "$b/include/config/kernel.release") == 6.12.69-g470f9dccbdc4-dirty ]]
grep -F '#16 SMP Tue Dec 29 02:56:00 CST 2026' "$b/include/generated/utsversion.h"
build INSTALL_MOD_PATH="$D/modstage" INSTALL_MOD_STRIP=1 modules_install
echo KERNEL16_OK
