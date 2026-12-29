#!/bin/bash
# WSL: bash test-probe.sh <directory produced by build.sh>
set -euo pipefail
out=$(realpath -e "${1:?build output}")
probe=$out/probe-ffmpeg
shim=$out/w603e-wili-hevc62.so
work=$(mktemp -d "$out/.abi-test.XXXXXXXX")
trap 'rm -f -- "$work"/{mock.c,versions,libavcodec.so.62,log}; rmdir -- "$work"' EXIT
cd "$work"
cat > mock.c <<'C'
#include <string.h>
#ifndef NO_OPEN
void avcodec_open2(void) {}
#endif
void av_bsf_alloc(void) {}
void av_bsf_init(void) {}
#ifndef NO_FREE
void av_bsf_free(void) {}
#endif
void avcodec_parameters_from_context(void) {}
const void *av_bsf_get_by_name(const char *name) {
#ifdef NO_FILTER
    (void)name;
    return 0;
#else
    return strcmp(name, "hevc_mp4toannexb") ? 0 : name;
#endif
}
C
lib=$work/libavcodec.so.62
run=(qemu-aarch64 -L /usr/aarch64-linux-gnu)
compile() {
    aarch64-linux-gnu-gcc -Wall -Wextra -Werror -O2 -fPIC -shared mock.c -o "$lib" "$@"
}
reject() {
    local want=$1
    shift
    if "${run[@]}" "$@" "$probe" "$lib" > log 2>&1; then
        echo "unexpected success: $want" >&2; exit 1
    fi
    grep -F -- "$want" log || { cat log >&2; exit 1; }
}
# Same filename for every fixture. A filename / FFmpeg version check would
# incorrectly accept all of these. Never load the mocks outside QEMU.
echo 'LIBAVCODEC_62 { global: av*; local: *; };' > versions
map=-Wl,--version-script=versions
compile "$map"
"${run[@]}" "$probe" "$lib"
compile "$map" -DNO_FREE
reject 'av_bsf_free@LIBAVCODEC_62'
compile "$map" -DNO_FILTER
reject 'missing BSF hevc_mp4toannexb'
compile "$map" -DNO_OPEN
reject 'avcodec_open2@LIBAVCODEC_62' -E "LD_PRELOAD=$shim"
# A direct dependency exporting the right name must not satisfy the probe.
compile "$map" -DNO_OPEN -Wl,--no-as-needed "$shim"
reject 'avcodec_open2@LIBAVCODEC_62'
echo 'LIBAVCODEC_61 { global: av_bsf_init; }; LIBAVCODEC_62 { global: av*; local: *; };' > versions
compile "$map"
reject 'av_bsf_init@LIBAVCODEC_62'
compile
reject 'avcodec_open2@LIBAVCODEC_62'
echo 'ARM64 probe: all cases passed'
