#!/bin/sh
# Passed to the app's sh via -ec; stdin contains only the ARM64 probe.
set -eu
mode=$1 dir=$2 command=$3 digest=$4
die() { echo "wiliwili: $*" >&2; exit 1; }
[ "${FLATPAK_ID:-}" = cn.xfangfang.wiliwili ] || die '不是目标应用的沙箱'
[ "$dir" = "$XDG_DATA_HOME/w603e-vaapi" ] || die '应用数据目录不匹配'
[ -r /dev/mpp_service ] && [ -w /dev/mpp_service ] || die '沙箱无权访问 /dev/mpp_service'
[ "${LD_LIBRARY_PATH:-}" = "$dir" ] || die 'LD_LIBRARY_PATH 不匹配'
if [ "$mode" = installed ]; then
    [ "${MESA_GL_VERSION_OVERRIDE:-}" = 3.2 ] && [ "${MESA_GLSL_VERSION_OVERRIDE:-}" = 150 ] &&
        [ "${LIBVA_DRIVER_NAME:-}" = rockchip ] && [ "${LIBVA_DRIVERS_PATH:-}" = "$dir" ] &&
        [ "${LD_PRELOAD:-}" = "$dir/w603e-wili-hevc62.so" ] || die '覆盖层未生效'
    grep -Fq " $LD_PRELOAD" "/proc/$$/maps" || die 'HEVC 适配库没有加载'
    unset LD_PRELOAD
    deps=$(/lib/ld-linux-aarch64.so.1 --list "$dir/rockchip_drv_video.so")
    printf '%s\n' "$deps" | grep -Fq "=> $dir/librockchip_mpp.so.1 " || die '未解析到私有 MPP 库'
fi
[ -z "${LD_PRELOAD:-}" ] || die '探测环境存在预加载库'
# Resolve the real application's dependency tree, not an arbitrary .so on
# the search path, the host's FFmpeg, or a possibly different mpv CLI.
player=$(command -v "$command") || die "找不到应用入口：$command"
deps=$(/lib/ld-linux-aarch64.so.1 --list "$player") || die "无法解析 $player 的动态依赖"
codec=$(printf '%s\n' "$deps" | awk '
    $1 ~ /^libavcodec\.so(\.|$)/ { n++; if ($2 == "=>" && $3 ~ /^\//) path=$3 }
    END { if (n != 1 || !path) exit 1; print path }
') || die "$player 没有唯一可解析的 libavcodec，停止适配"
probe=$(mktemp /tmp/w603e-abi.XXXXXXXX)
trap 'rm -f -- "$probe"' EXIT
cat > "$probe"
printf '%s  %s\n' "$digest" "$probe" | sha256sum --quiet -c - || die '探测程序传输校验失败'
chmod 700 "$probe"
"$probe" "$codec"
