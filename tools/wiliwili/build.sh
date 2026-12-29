#!/bin/bash
# Run under WSL with the existing unmodified #16 cross-build tree.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
ff=$(realpath -e "${1:?FFmpeg 8.1 headers (including libavutil/avconfig.h)}")
mkdir -p "${2:?directory for the app-private libraries and ABI probe}"
out=$(realpath -e "$2")
[[ $out == /mnt/j/* && -f $ff/libavcodec/avcodec.h && -f $ff/libavutil/avconfig.h ]]
cd "$here"
python3 build-mpp.py "$out"
bash build-va.sh "$out"
aarch64-linux-gnu-gcc -O2 -fPIC -shared -I"$ff" -Wall -Wextra -Werror \
    -Wl,-z,defs,-z,relro,-z,now,--version-script=hevc-ps62.map \
    -o "$out/w603e-wili-hevc62.so" hevc-ps62.c -ldl
aarch64-linux-gnu-gcc -O2 -fPIE -pie -I"$ff" -Wall -Wextra -Werror \
    -Wl,-z,defs,-z,relro,-z,now -o "$out/probe-ffmpeg" probe-ffmpeg.c -ldl
install -m 755 apply.sh "$out/"
install -m 644 sandbox-check.sh README_R2_zh-CN.txt "$out/"
cd "$out"
sha256sum librockchip_mpp.so.1 rockchip_drv_video.so w603e-wili-hevc62.so probe-ffmpeg sandbox-check.sh > SHA256SUMS
sha256sum -c SHA256SUMS
