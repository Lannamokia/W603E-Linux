#!/bin/bash
# Pair the complete rebuilt module tree and FIT with this private Mesa root.
set -Eeuo pipefail
export LC_ALL=C TZ=Asia/Shanghai
here=$(cd "$(dirname "$0")" && pwd -P)
base=/root/work/w603e-sc-port.Bmr9RolE
D=/root/work/w603e-mesa16
R=$D/rootfs
mountpoint -q /mnt/j && [[ $(realpath -e "$D/fit") == /mnt/j/w603e-build-cache/mesa16/fit ]] || exit 1
rel=$(cat "$D/build/include/config/kernel.release")
[[ $rel == 6.12.69-g470f9dccbdc4-dirty && -f $D/mesa-installed && $(realpath "$R") == "$R" ]]
if findmnt -ln -o TARGET | grep -E "^$R(/|$)"; then exit 1; fi
[[ $(sha256sum "$base/fit/rk-kernel.dtb" | cut -d' ' -f1) == 37dc841012c06f5e5594b139bf61971e39cc496c64d7bf77020c395d947bb1f6 ]]
if grep -Ev '^[-+ ](MALI[A-Z0-9_]*|LARGE_PAGE_SUPPORT|DRM_(IGNORE_IOTCL_PERMIT|GEM_SHMEM_HELPER|PANFROST|SCHED)|CIFS(_[A-Z0-9_]+)?|NETFS_[A-Z_]+|SMBFS|NLS_UCS2_UTILS|FSCACHE|RUSTC_(LLVM_)?VERSION) ' "$D/config.diff"; then exit 1; fi
src=$D/modstage/lib/modules/$rel
dst=$R/usr/lib/modules/$rel
[[ -s $src/modules.order && -d $dst && ! -L $dst ]]
diff -u <(sort /root/work/w603e-next/rootfs/usr/lib/modules/"$rel"/modules.order) <(sort "$src/modules.order")
rsync -aHAX --delete --exclude=/build --exclude=/source "$src/" "$dst/"
rm -f "$dst/build" "$dst/source"
depmod -b "$R" -e -F "$D/build/System.map" "$rel" 2> "$D/depmod.log"
if [[ -s $D/depmod.log ]]; then cat "$D/depmod.log" >&2; exit 1; fi
(cd "$src"; diff -u <(sort modules.order) <(find kernel -name '*.ko' | sort); sha256sum modules.{order,builtin,builtin.modinfo} $(sort modules.order) > "$D/modules.sha256")
(cd "$dst"; sha256sum --quiet -c "$D/modules.sha256")
bash "$here/check-smb.sh" "$R"
bash "$here/mesa-desktop.sh" "$R"
bash "$here/../power-rootfs.sh" install "$R"
cd "$D/fit"
cp "$base"/fit/logo{,_kernel}.bmp .
cp "$D/build/arch/arm64/boot/dts/rockchip/rk3568-w603e-linux.dtb" rk-kernel.dtb
sed -e "s|$base/|$D/|g" -e 's/V2 SC8886 test 15/V2 SC8886 test 16 Mesa SMB/' -e 's/TRRS + SC8886/TRRS + SC8886 + Panfrost + CIFS/' "$base/fit/boot.its" > boot.its
"$D/build/scripts/resource_tool" --pack --image=resource.img rk-kernel.dtb logo.bmp logo_kernel.bmp
scratch=$(mktemp -d /tmp/w603e-checkfit.XXXXXXXX)
trap 'if [[ $scratch == /tmp/w603e-checkfit.???????? && $(realpath -e "$scratch") == "$scratch" ]]; then rm -rf --one-file-system -- "$scratch"; fi' EXIT
(cd "$scratch"; "$D/build/scripts/resource_tool" --unpack --image="$D/fit/resource.img")
for f in rk-kernel.dtb logo.bmp logo_kernel.bmp; do cmp "$scratch/out/$f" "$f"; done
export SOURCE_DATE_EPOCH=$(date -d '2026-12-29 02:56:00 +0800' +%s)
/root/work/W603E-Linux/uboot-build/tools/mkimage -f boot.its -E -p 0x800 boot.img > mkimage.log
sha256sum boot.img resource.img | tee "$D/fit.sha256"
head -10 mkimage.log
echo FIT16_OK
