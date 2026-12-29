#!/bin/bash
# Only in an isolated Linux build container. Do not overwrite development trees.
set -Eeuo pipefail
cd "$(dirname "$0")/.."
P=$PWD
[[ $EUID == 0 && ! -e /root/work/w603e-mesa16 && ! -e /mnt/j/w603e-build-cache/mesa16 && ! -e out ]]
sha256sum -c inputs/board.sha256
(cd inputs; sha256sum --quiet -c debian.sha256)
work=/root/work; cache=/mnt/j/w603e-build-cache/mesa16
mkdir -p "$work" "$cache" "$work/rockchip-vaapi/src" "$work/rk612/headset-v3"
tar --zstd -xf inputs/board.tar.zst -C "$work"
for dir in fit flatpak kio-build sdio-r4 smb; do mv -T "$work/$dir" "$cache/$dir"; done
mv -T "$work/out" "$P/out"
cp inputs/va-src/* "$work/rockchip-vaapi/src/"
cp inputs/audio-files "$work/rk612/headset-v3/files"
base=$work/w603e-mesa16
cp configs/mesa16.config "$base/build/.config"
ln -s "$cache/fit" "$base/fit"
mkdir "$base/rootfs"
(cd inputs; while read -r digest file; do cat "$file"; done <debian.sha256) | zstd -dc | tar --numeric-owner --xattrs --xattrs-include='security.capability' -xf - -C "$base/rootfs"
cd "$base/rootfs"
chmod 0640 etc/shadow etc/gshadow
chown 0:42 etc/shadow etc/gshadow
chmod 0444 etc/machine-id
[[ ! -s etc/machine-id && ! -e var/lib/dbus/machine-id ]]
awk -F: '$2!="!"{exit 1}' etc/shadow etc/gshadow
[[ -z $(find . -type f \( -name 'ssh_host_*' -o -name 'authorized_keys*' -o -name '*.nmconnection' -o -name '.*_history' \) -print -quit) ]]
chroot . /usr/bin/id w603e
