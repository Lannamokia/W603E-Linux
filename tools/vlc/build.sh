#!/bin/bash
# WSL Debian: patch a scratch copy only. Output must be on the host drive.
set -euo pipefail
out=$(realpath -e "${1:?output directory}")
here=$(cd "$(dirname "$0")" && pwd -P)
bash "$here/../vaapi/build.sh" vlc "$out"
work=$(mktemp -d "$out/.vlc.XXXXXXXX")
trap 'rm -f -- "$work/hevc-ps.so"; rmdir "$work"' EXIT
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -Werror -fPIC -shared -I/root/work/ffmpeg-inc \
    "$here/hevc-ps.c" -Wl,-z,defs -Wl,--version-script="$here/hevc-ps.map" -ldl -pthread -o "$work/hevc-ps.so"
mv -T "$work/hevc-ps.so" "$out/hevc-ps.so"
sha256sum "$out/hevc-ps.so"
