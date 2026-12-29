#!/bin/bash
# Update the existing, fixed #14 power setup only. Do not restart a live bus.
set -euo pipefail
cd "$(dirname "$0")"
[[ $EUID == 0 ]] || { echo 'Run with sudo bash install.sh' >&2; exit 1; }
sha256sum --check SHA256SUMS
grep -zqxF 'zte,w603e-mh' /proc/device-tree/compatible
[[ $(uname -r) == 6.12.69-g470f9dccbdc4-dirty ]]
case $(uname -v) in
    '#14 SMP Mon Dec 28 21:42:34 CST 2026'|'#15 SMP Tue Dec 29 01:19:52 CST 2026') ;;
    *) echo 'Unsupported W603E kernel' >&2; exit 1 ;;
esac
bin=/usr/local/sbin/w603e-usb-host
[[ -f $bin && ! -L $bin ]]
sha256sum -c - <<'HASHES'
7f5a18ee89c36692583624731a820fe7cd97a0c42e4cd4d350db18fea6631132  /etc/systemd/system/w603e-usb-host.service
4891e38bfc12353438342f0b29a09b795a3859f0778d958e890015c4f292de7f  /etc/systemd/system/w603e-sbs-notify.service
46d4c31b82229095810f7890fae19815d79bf21f746a969822aba596fc2cb8ed  /usr/local/lib/w603e/w603e_usb0_power.ko
95738f26a3dbb73973c7119fdcc3778f9811942a0f7d55faa56f149c8ee8ceac  /usr/local/lib/w603e/w603e_sbs_notify.ko
HASHES
if cmp -s w603e-usb-host "$bin"; then echo 'USB helper already installed'; exit 0; fi
echo "0c587f2abf31f92362f909b9e8d9845b244940880e45d36d42d6147a04f16a99  $bin" | sha256sum -c -
backup=$(mktemp -d /var/backups/w603e-test15.XXXXXXXX)
cp -p "$bin" "$backup/"
tmp=$(mktemp "$bin.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
install -m 0755 -o root -g root w603e-usb-host "$tmp"
mv -T -- "$tmp" "$bin"
echo "Installed #14/#15 helper; original saved in $backup. No service or USB role changed."
