#!/bin/bash
# Compile tests to the caller's J: working directory. No board access here.
set -euo pipefail
out=$(realpath -e "${1:?existing directory on J:}")
[[ $out == /mnt/j/* ]]
cd "$(dirname "$0")"
cc=(aarch64-linux-gnu-gcc -O2 -Wall -Wextra -Werror -I/root/work/va-dev/usr/include -I/root/work/ffmpeg-inc)
"${cc[@]}" test-va.c -pthread -ldl -o "$out/test-va"
"${cc[@]}" test-frames.c -ldl -o "$out/test-frames"
install -m 755 test-headless.sh "$out/test-headless.sh"
qemu-aarch64-static -L /usr/aarch64-linux-gnu "$out/test-va"
