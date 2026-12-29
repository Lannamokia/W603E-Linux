#!/bin/bash
# Prepare the next #15 development root only. No boot, filesystem or RKFW packing.
# Run as root under WSL Debian with qemu-aarch64 binfmt enabled.
set -Eeuo pipefail
export LC_ALL=C ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
unset LOCALVERSION KBUILD_MODPOST_WARN
here=$(cd "$(dirname "$0")" && pwd -P)
src=${W603E_SC_TREE:-/root/work/w603e-sc-port.Bmr9RolE}
base=/root/work/debian-niri
work=${1:-/root/work/w603e-next}
[[ $EUID == 0 && $work =~ ^/root/work/w603e-[a-zA-Z0-9_.-]+$ && ! -e $work ]]
if findmnt -ln -o TARGET | grep -E "^$base(/|$)"; then echo 'Unmount the base first' >&2; exit 1; fi
# The running #15 was built without CIFS. Only add modular dependencies; link
# against the actual #15 vmlinux.o, never a stub symvers or a rebuilt kernel.
(cd "$src/build" && sha256sum -c - <<'HASH'
a81e575c3d55d5237067c60ee57f34a30fc45fbf5568518a5c2c8d478c81641c  arch/arm64/boot/Image
8aa21c86d5f9f0b9cd425f2a28a1e1a2a52ede0329761cfdfe3ced936920347f  vmlinux.o
b66d3cc171848ae9118bb19112957a0da090f26afbd6d894a5f553f6c2da3585  .config
HASH
)
mkdir -m 0700 "$work"
b=$work/build
R=$work/rootfs
mkdir "$b" "$R"
rel=$(cat "$src/build/include/config/kernel.release")
[[ $rel == 6.12.69-g470f9dccbdc4-dirty ]]
cp "$src/build/.config" "$b/"
"$src/kernel/scripts/config" --file "$b/.config" -m CIFS -e CIFS_XATTR -e CIFS_UPCALL -e CIFS_DFS_UPCALL -d CIFS_ALLOW_INSECURE_LEGACY -d SMB_SERVER
build() { make -s -C "$src/kernel" O="$b" -j"${JOBS:-10}" "$@"; }
build olddefconfig
"$src/kernel/scripts/diffconfig" "$src/build/.config" "$b/.config" | tee "$work/config.diff"
if grep -Ev '^[+ ](CIFS(_[A-Z0-9_]+)?|NETFS_[A-Z_]+|SMBFS|NLS_UCS2_UTILS|FSCACHE|RUSTC_(LLVM_)?VERSION) ' "$work/config.diff"; then exit 1; fi
for setting in CIFS=m NETFS_SUPPORT=m NLS_UCS2_UTILS=m SMBFS=m CIFS_XATTR=y CIFS_UPCALL=y CIFS_DFS_UPCALL=y; do grep -Fxq "CONFIG_$setting" "$b/.config"; done
for setting in CIFS_ALLOW_INSECURE_LEGACY SMB_SERVER; do grep -Fxq "# CONFIG_$setting is not set" "$b/.config"; done
build modules_prepare
cmp "$src/build/include/config/kernel.release" "$b/include/config/kernel.release"
cp "$src/build/vmlinux.o" "$b/"
modules=(fs/nls/nls_ucs2_utils.ko fs/netfs/netfs.ko fs/smb/common/cifs_{arc4,md4}.ko fs/smb/client/cifs.ko)
build "${modules[@]}"
awk '$3=="vmlinux"' "$b/Module.symvers" | cmp - "$src/build/vmlinux.symvers"
rsync -aHAXx --numeric-ids "$base/" "$R/"
[[ -f $R/etc/resolv.conf && ! -L $R/etc/resolv.conf && ! -e $R/usr/sbin/policy-rc.d && ! -e $R/etc/apt/w603e-build.list ]]
cp /etc/resolv.conf "$R/etc/resolv.conf"
printf '#!/bin/sh\nexit 101\n' > "$R/usr/sbin/policy-rc.d"
chmod 0755 "$R/usr/sbin/policy-rc.d"
printf 'deb https://deb.debian.org/debian trixie main\ndeb https://deb.debian.org/debian-security trixie-security main\n' > "$R/etc/apt/w603e-build.list"
apt_in_root() {
    chroot "$R" /usr/bin/env LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Languages=none -o Acquire::Retries=2 -o Acquire::https::Timeout=25 -o Dir::Etc::sourcelist=/etc/apt/w603e-build.list -o Dir::Etc::sourceparts=- "$@"
}
apt_in_root update --error-on=any
apt_in_root install -y --no-remove --no-install-recommends kio-extras cifs-utils smbclient keyutils
rm "$R/usr/sbin/policy-rc.d" "$R/etc/apt/w603e-build.list"
cp -a "$base/etc/resolv.conf" "$R/etc/resolv.conf"
chroot "$R" /usr/bin/dpkg --audit > "$work/dpkg-audit.log"
[[ ! -s $work/dpkg-audit.log ]]
moddir="$R/usr/lib/modules/$rel"
for m in "${modules[@]}"; do
    install -Dm0644 "$b/$m" "$moddir/kernel/$m"
    aarch64-linux-gnu-strip --strip-debug "$moddir/kernel/$m"
    printf 'kernel/%s\n' "$m" >> "$moddir/modules.order"
done
# Check every imported symbol, not just the shared #14/#15 release string.
depmod -b "$R" -e -F "$src/build/System.map" "$rel" 2> "$work/depmod.log"
if [[ -s $work/depmod.log ]]; then cat "$work/depmod.log" >&2; exit 1; fi
bash "$here/check-smb.sh" "$R"
(cd "$moddir/kernel" && sha256sum "${modules[@]}") > "$work/modules.sha256"
echo "Ready: $R (not an image)"
