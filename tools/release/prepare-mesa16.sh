#!/bin/bash
# Create a private root from the SMB candidate, not a live device. Never upgrade the desktop.
set -Eeuo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd -P)
base=/root/work/w603e-next/rootfs
D=/root/work/w603e-mesa16
R=$D/rootfs
[[ $EUID == 0 && -d $D && ! -L $R && ! -e $D/mesa-installed ]]
if findmnt -ln -o TARGET | grep -E "^($base|$R)(/|$)"; then exit 1; fi
if [[ ! -e $R ]]; then rsync -aHAXx --numeric-ids "$base/" "$R/"; fi
cd "$R"
[[ $(pwd -P) == "$R" && -f etc/resolv.conf && ! -L etc/resolv.conf && ! -e usr/sbin/policy-rc.d ]]
# Remove the apt hook before any dpkg transaction, including libc-bin triggers.
rm -f etc/apt/apt.conf.d/99-w603e-mali-links usr/local/sbin/w603e-mali-links.sh
cp /etc/resolv.conf etc/resolv.conf
printf '#!/bin/sh\nexit 101\n' > usr/sbin/policy-rc.d
chmod 0755 usr/sbin/policy-rc.d
trap 'rm -f usr/sbin/policy-rc.d etc/apt/w603e-build.list; cp -a "$base/etc/resolv.conf" etc/resolv.conf' EXIT
printf 'deb https://deb.debian.org/debian trixie main\ndeb https://deb.debian.org/debian-security trixie-security main\ndeb https://deb.debian.org/debian trixie-backports main\n' > etc/apt/w603e-build.list
apt_in() { chroot . /usr/bin/env LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::Languages=none -o Acquire::Retries=3 -o Acquire::https::Timeout=45 -o Dir::Etc::sourcelist=/etc/apt/w603e-build.list -o Dir::Etc::sourceparts=- "$@"; }
apt_in update --error-on=any
mesa=(libgl1-mesa-dri libglx-mesa0 libegl-mesa0 mesa-libgallium libgbm1 mesa-vulkan-drivers)
glvnd=(libegl1 libgles1 libgles2 libgl1 libglx0)
chroot . apt-mark unhold "${mesa[@]}" libegl1 libgles2 libgl1 libglx0 libdrm2 libdrm-common libdrm-amdgpu1 libdrm-nouveau2 libdrm-radeon1
opts=(--no-remove --no-install-recommends install --reinstall "${mesa[@]/%/=26.1.6-1~bpo13+1}" "${glvnd[@]}" mesa-utils)
apt_in -s "${opts[@]}" | tee "$D/apt-sim.log"
if awk '/^Inst /{print $2}' "$D/apt-sim.log" | grep -vxFf <(printf '%s\n' "${mesa[@]}" "${glvnd[@]}" mesa-utils mesa-utils-bin libz3-4 libllvm19); then exit 1; fi
apt_in -y --download-only "${opts[@]}"
L=usr/lib/aarch64-linux-gnu
for f in "$L"/{libEGL.so.1{,.1.0},libGLESv2.so.2{,.1.0},libGLESv1_CM.so.1{,.2.0},libgbm.so.1{,.0.0},libmali.so.1}; do
    if [[ -L $f && $(readlink "$f") == mali/libmali-* ]]; then unlink "$f"; fi
done
rm -f "$L"/mali/libmali-bifrost-g52-g29p1-gles.so "$L"/mesa-orig/{libEGL.so.1.1.0,libGLESv2.so.2.1.0,libGLESv1_CM.so.1.2.0,libgbm.so.1.0.0}
for dir in "$L"/{mesa-orig,mali}; do if [[ -d $dir ]]; then rmdir "$dir"; fi; done
apt_in -y --no-download "${opts[@]}"
# Backports has lower priority than stable; only installed backports follow it.
printf 'deb https://deb.debian.org/debian trixie-backports main\n' > etc/apt/sources.list.d/w603e-mesa.list
chroot . /sbin/ldconfig
apt_in check
chroot . dpkg --audit > "$D/dpkg-audit.log"
[[ ! -s $D/dpkg-audit.log && -s $L/dri/panfrost_dri.so ]]
touch "$D/mesa-installed"
echo MESA_PACKAGES_OK
