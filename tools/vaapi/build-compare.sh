#!/bin/bash
set -euo pipefail
out=$(realpath -e "${1:?output directory on J:}")
inc=$(realpath -e "${2:?ARM64 include directory containing libavformat/avformat.h}")
[[ $out == /mnt/j/* && -f $inc/libavformat/avformat.h ]]
cd "$(dirname "$0")"
lib=/root/work/w603e-mesa16/rootfs/usr/lib/aarch64-linux-gnu
aarch64-linux-gnu-gcc -O3 -mcpu=cortex-a55 -Wall -Wextra -Werror -I"$inc" -I/root/work/ffmpeg-inc compare-avc.c \
    -L"$lib" -Wl,-rpath-link,"$lib:$lib/samba:$lib/pulseaudio:$lib/blas:$lib/lapack" -Wl,--allow-shlib-undefined \
    -l:libavformat.so.61 -l:libavcodec.so.61 -l:libavutil.so.59 -lm -o "$out/compare-avc"
