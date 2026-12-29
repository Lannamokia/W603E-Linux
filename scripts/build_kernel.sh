#!/usr/bin/env bash
# Run inside WSL Debian (root) to build the RK3568 5.10 kernel.
# Source provenance:
#   rk356x_linux5.10_release_20241220_v1.4.0c SDK (Firefly)
#   kernel tag refs/tags/rk356x/linux5.10_release_v1.4.0c
#   commit 34d433bc5e754fb34a618049e103920a6737b508, Linux 5.10.198
set -euo pipefail

SDK=${SDK:-/root/work/W603E-Linux/sdk}
SRC=${SRC:-$SDK/kernel}
OUT=${OUT:-/root/work/W603E-Linux/build}
TC=${TC:-$SDK/prebuilts/gcc/linux-x86/aarch64/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin/aarch64-none-linux-gnu-}
JOBS=${JOBS:-$(nproc)}

export ARCH=arm64
export SUBARCH=arm64

if [ "${1:-}" = "menuconfig" ] || [ "${1:-}" = "defconfig" ]; then
    make -C "$SRC" O="$OUT" CROSS_COMPILE="$TC" "$@"
    exit $?
fi

if [ ! -f "$OUT/.config" ]; then
    make -C "$SRC" O="$OUT" CROSS_COMPILE="$TC" rockchip_linux_defconfig
fi

make -C "$SRC" O="$OUT" CROSS_COMPILE="$TC" -j"$JOBS" "${@:-Image dtbs}"
