#!/bin/bash
# Offline checks only. modprobe must never load arm64 modules into the WSL host.
set -euo pipefail
R=$(realpath -e "${1:?supply the staged arm64 root}")
rel=6.12.69-g470f9dccbdc4-dirty
[[ $R != / && -d $R/usr/lib/modules/$rel ]]
if [[ ${2:-} == mesa16 ]]; then
    here=$(cd "$(dirname "$0")" && pwd -P)
    (
        cd "$R/usr/lib/modules/$rel"
        if [[ ${3:-} == r4 ]]; then
            bash "$here/sdio-r4.sh" check "$R"
        else
            sha256sum --quiet -c "$here/mesa16-modules.sha256"
        fi
        diff -u <(sort modules.order) <(find kernel -name '*.ko' | sort)
        grep -Fxq 'kernel/drivers/gpu/drm/panfrost/panfrost.ko' modules.builtin
        echo "PASS: #16 module hashes and inventory ($(wc -l < modules.order) modules)"
    )
fi
for pkg in kio-extras cifs-utils smbclient keyutils; do
    [[ $(dpkg-query --admindir="$R/var/lib/dpkg" -W -f='${db:Status-Status}:${Architecture}' "$pkg") == installed:arm64 ]]
done
for f in usr/lib/aarch64-linux-gnu/qt6/plugins/kf6/kio/smb.so etc/request-key.d/cifs.spnego.conf etc/request-key.conf etc/samba/smb.conf; do
    [[ -s $R/$f ]]
done
for f in usr/sbin/{mount.cifs,cifs.upcall,request-key,key.dns_resolver} usr/bin/{smbclient,keyctl}; do
    [[ -x $R/$f ]]
done
[[ ! -e $R/usr/sbin/smbd ]]
for alias in fs-cifs fs-smb3; do
    deps=$(modprobe -d "$R" -S "$rel" -C /dev/null --show-depends "$alias")
    for m in cifs cifs_arc4 cifs_md4 netfs nls_ucs2_utils; do
        grep -Fq "/$m.ko" <<< "$deps"
        [[ $(modinfo -b "$R" -k "$rel" -F vermagic "$m") == "$rel SMP mod_unload aarch64"* ]]
    done
done
chroot "$R" /usr/bin/smbclient --version
chroot "$R" /usr/sbin/mount.cifs -V
echo 'PASS: Dolphin SMB worker, SMB tools and CIFS/SMB3 dependency resolution (offline)'
