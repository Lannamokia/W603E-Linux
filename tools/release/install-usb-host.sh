#!/bin/bash
# Install the W603E V2 RC1 host service without flashing or rebooting.
set -euo pipefail
cd "$(dirname "$0")"
[[ $EUID == 0 ]] || { echo 'Run with sudo bash install.sh'; exit 1; }
grep -zqxF 'zte,w603e-mh' /proc/device-tree/compatible
[[ $(uname -r) == 6.12.69-g470f9dccbdc4-dirty && $(uname -v) == '#14 SMP Mon Dec 28 21:42:34 CST 2026' && -f /sys/bus/platform/devices/fe8a0000.usb2-phy/otg_mode ]] || { echo 'Requires W603E RC1'; exit 1; }
sha256sum -c SHA256SUMS
# v1 forced Host without preventing BQ OTG boost. Never reset a live bus here.
echo '46d4c31b82229095810f7890fae19815d79bf21f746a969822aba596fc2cb8ed  w603e_usb0_power.ko' | sha256sum -c -
if [[ $(cat /sys/bus/platform/devices/fe8a0000.usb2-phy/otg_mode) == host && ! -d /sys/module/w603e_usb0_power ]]; then
    echo 'Eject and unplug USB0 devices, stop the old w603e-usb-host service and retry from OTG.' >&2
    exit 1
fi
bin=/usr/local/sbin
unit=/etc/systemd/system/w603e-usb-host.service
backup=/var/backups/w603e-usb-host
if ! cmp -s w603e-reboot-loader "$bin/w603e-reboot-loader"; then
    echo "e33f6a8c7c8b956005e90c7a065c8a126de4af474befbe24adb5675313559188  $bin/w603e-reboot-loader" | sha256sum -c -
    install -d -m 0700 "$backup"
    cp -an "$bin/w603e-reboot-loader" "$backup/w603e-reboot-loader.rc1"
fi
[[ ! -e $unit ]] || cmp "$unit" w603e-usb-host.service
if [[ -e $bin/w603e-usb-host ]] && ! cmp -s "$bin/w603e-usb-host" w603e-usb-host; then
    echo "b9f7c920ba77cb6ab92596e1e0280df63d489058f37cee642c1dd833492c2877  $bin/w603e-usb-host" | sha256sum -c -
    install -d -m 0700 "$backup"
    cp -an "$bin/w603e-usb-host" "$backup/w603e-usb-host.v1"
fi
install -Dm0644 w603e_usb0_power.ko /usr/local/lib/w603e/w603e_usb0_power.ko
install -m 0755 w603e-usb-host w603e-reboot-loader "$bin/"
install -m 0644 w603e-usb-host.service "$unit"
systemd-analyze verify "$unit"
systemctl daemon-reload
systemctl enable --now w603e-usb-host.service
systemctl is-active w603e-usb-host.service
cat /sys/bus/platform/devices/fe8a0000.usb2-phy/otg_mode
lsusb -t
