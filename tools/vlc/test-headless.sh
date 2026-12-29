#!/bin/bash
# Board only. Run from a private test directory containing the two libraries,
# test-va, test-frames and the synthetic packet records. No desktop needed.
set -euo pipefail
cd "$(dirname "$0")"
ulimit -c 0
umask 077
[[ $(id -u) != 0 && $(hostname) == w603e ]]
unset DISPLAY WAYLAND_DISPLAY
check_memory() {
    awk '/MemAvailable:/ {exit ($2 >= 460800 ? 0 : 1)}' /proc/meminfo || {
        echo 'Skip: less than 450 MiB available' >&2; exit 75;
    }
}
check_memory
timeout -k 2 10 ./test-va "$PWD/rockchip_drv_video.so"
irq() { awk '/\.rkvdec$/ {n+=$2+$3+$4+$5} END {print n+0}' /proc/interrupts; }
for codec in hevc main10 avc; do
    check_memory
    [[ -s $codec.pkt ]]
    before=$(irq)
    : > "va-$codec.log"
    timeout -k 2 20 env LIBVA_DRIVER_NAME=rockchip LIBVA_DRIVERS_PATH="$PWD" \
        LD_PRELOAD="$PWD/hevc-ps.so" RK_VAAPI_LOG="$PWD/va-$codec.log" \
        ./test-frames "$codec.pkt" "$codec" /dev/dri/renderD128
    echo "$codec: RKVDEC IRQ +$(($(irq)-before))"
    awk '/copied=1/{n++} /copied=0|TIMEOUT|missing parameter sets|failed/{e++}
        END{print "copied=" n+0, "errors=" e+0; exit (n!=72 || e!=0)}' "va-$codec.log"
done
