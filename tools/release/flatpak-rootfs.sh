#!/bin/bash
# Cache: 29 ARM64/all packages from the #16 signed APT indexes (no upgrades),
# plus the original https://dl.flathub.org/repo/flathub.flatpakrepo.
set -Eeuo pipefail
trap 'echo "Flatpak failed: $LINENO $BASH_COMMAND" >&2' ERR
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
cache=/mnt/j/w603e-build-cache/mesa16/flatpak
mirror=https://mirrors.ustc.edu.cn/flathub
[[ $EUID == 0 && $root != / && -f $root/etc/debian_version && ( $mode == install || $mode == check ) ]]
cd "$root"
if [[ $mode == install ]]; then
    (cd "$cache"; sha256sum --quiet -c "$here/flatpak16.sha256")
    [[ ! -e usr/sbin/policy-rc.d && ! -L usr/sbin/policy-rc.d && ! -e var/lib/flatpak && ! -e tmp/flatpack16 ]]
    mkdir -m 0700 tmp/flatpack16
    printf '#!/bin/sh\nexit 101\n' > usr/sbin/policy-rc.d
    chmod 755 usr/sbin/policy-rc.d
    cleanup() {
        rm -f usr/sbin/policy-rc.d tmp/flatpack16/*.deb tmp/flatpack16/flathub.flatpakrepo
        rmdir tmp/flatpack16
    }
    trap cleanup EXIT
    [[ -d proc && ! -L proc ]] && ! mountpoint -q proc || exit 1
    mount -t proc -o ro,nosuid,nodev,noexec proc proc
    trap 'umount proc; cleanup' EXIT
    while read -r digest file; do
        [[ $file == *.deb ]] || continue
        install -m 0644 "$cache/$file" tmp/flatpack16/
    done < "$here/flatpak16.sha256"
    chroot . /usr/bin/env LC_ALL=C DEBIAN_FRONTEND=noninteractive /bin/sh -ec '
        dpkg --unpack /tmp/flatpack16/*.deb
        dpkg --configure -a
        dpkg --audit
    '
    sed "s|^Url=.*|Url=$mirror|" "$cache/flathub.flatpakrepo" > tmp/flatpack16/flathub.flatpakrepo
    # Deliberately offline: the first online metadata refresh belongs to Discover.
    unshare -n chroot . /usr/bin/flatpak remote-add --system --no-authenticator-install --from flathub /tmp/flatpack16/flathub.flatpakrepo
    unshare -n chroot . /usr/bin/flatpak remotes --system --columns=name,url | grep -Fx "flathub"$'\t'"$mirror"
fi
for n in flatpak plasma-discover plasma-discover-backend-flatpak kde-config-flatpak kde-config-updates xdg-user-dirs p11-kit; do
    [[ $(dpkg-query --admindir="$root/var/lib/dpkg" -W -f='${db:Status-Status}' "$n") == installed ]]
done
conf=var/lib/flatpak/repo/config
for line in '[remote "flathub"]' "url=$mirror" 'gpg-verify=true' 'gpg-verify-summary=true'; do grep -Fxq "$line" "$conf"; done
echo 'c504fa5dc891df6cfcc10021dd9addf08459007f1787f40b9c6fd3c7e58416ea  var/lib/flatpak/repo/flathub.trustedkeys.gpg' | sha256sum --quiet -c -
[[ ! -d var/lib/flatpak/app && ! -d var/lib/flatpak/runtime && ! -e home/w603e/.var ]]
chroot . /usr/bin/flatpak --version
echo 'PASS: Discover, Flatpak, USTC Flathub, signed summaries and commits'
