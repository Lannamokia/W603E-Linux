#!/bin/bash
# Build the small shim only, or also the optional GBM lifetime test.
set -euo pipefail
cd "$(dirname "$0")"
out=$(realpath -e "${1:?existing output directory}")
cc=${CC:-aarch64-linux-gnu-gcc}
flags=(-Wall -Wextra -Werror -O2 -fstack-protector-strong -Wl,-z,relro,-z,now)
"$cc" "${flags[@]}" -shared -fPIC -Wl,-z,defs -o "$out/libw603e-prime-close.so" prime-close.c -ldl -pthread
if [[ $# -gt 1 ]]; then
    lib=$(realpath -e "$2/usr/lib/aarch64-linux-gnu")
    # Cross build using the portable GBM header, not the host's libc headers.
    tmp=$(mktemp -d "$out/gbm-header.XXXXXXXX")
    trap 'rm -f "$tmp/gbm.h"; rmdir "$tmp"' EXIT
    cp /usr/include/gbm.h "$tmp/"
    "$cc" "${flags[@]}" -I"$tmp" -I"${DRI3_HEADERS:-/usr/include/xcb}" -I/usr/include/xcb \
        test-prime.c -L"$lib" -Wl,-rpath-link,"$lib" -l:libgbm.so.1 -l:libxcb.so.1 \
        -l:libxcb-dri3.so.0 -o "$out/test-prime"
fi
