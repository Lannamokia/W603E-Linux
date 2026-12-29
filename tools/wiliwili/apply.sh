#!/bin/bash
# Run as the KDE user. No app or runtime version allowlist.
set -euo pipefail
umask 077
die() { echo "wiliwili: $*" >&2; exit 1; }
[[ $# == 0 || ( $# == 1 && $1 == --check ) ]] || die '用法：bash apply.sh [--check]'
[[ $EUID != 0 ]] || die '请用 KDE 普通用户运行，不要使用 sudo'
[[ $(uname -m) == aarch64 ]] && grep -Fxqz rockchip,rk3568 /proc/device-tree/compatible || die '需要 RK3568 ARM64'
[[ -r /dev/mpp_service && -w /dev/mpp_service ]] || die '无权访问 /dev/mpp_service'
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$UID}
export DBUS_SESSION_BUS_ADDRESS=${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}
app=cn.xfangfang.wiliwili
dir=$HOME/.var/app/$app/data/w603e-vaapi
userdir=${FLATPAK_USER_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/flatpak}
ov=$userdir/overrides/$app
backup=${XDG_STATE_HOME:-$HOME/.local/state}/w603e-wiliwili
libs=(librockchip_mpp.so.1 rockchip_drv_video.so w603e-wili-hevc62.so)
cd -- "$(dirname -- "$0")"
for f in "${libs[@]}" probe-ffmpeg SHA256SUMS sandbox-check.sh; do
    [[ -s $f && -f $f && ! -L $f ]] || die "缺少文件或不是普通文件：$f"
done
# Require every payload hash, even if the manifest was truncated.
sha256sum "${libs[@]}" probe-ffmpeg sandbox-check.sh | cmp -s - SHA256SUMS || die '适配包校验失败'
digest=$(sha256sum probe-ffmpeg); digest=${digest%% *}
upgrade=0
old_va=36f1efc92d6788d9c542f22cc12374c45fadd2641b1b17bed36b3e0d00f5dfdd
if [[ -e $dir || -L $dir ]]; then
    [[ -d $dir && -O $dir && ! -L $dir ]] || die "无法安全复用：$dir"
    for f in "${libs[@]}"; do
        [[ -f $dir/$f && -O $dir/$f && ! -L $dir/$f ]] || die "异常私有库：$dir/$f"
        if ! cmp -s "$f" "$dir/$f"; then
            [[ $f == rockchip_drv_video.so && $(sha256sum "$dir/$f") == "$old_va  $dir/$f" ]] ||
                die "已有私有库与此包不同，不覆盖：$dir/$f"
            upgrade=1
        fi
    done
    if (( upgrade )); then
        [[ -f $dir/SHA256SUMS && -O $dir/SHA256SUMS && ! -L $dir/SHA256SUMS ]] &&
            (cd "$dir" && sha256sum "${libs[@]}" | cmp -s - SHA256SUMS) || die '已有私有库校验表异常'
    fi
fi
[[ ! -L $ov && ( ! -e $ov || ( -f $ov && -O $ov ) ) ]] || die "异常 override 文件：$ov"
metadata=$(flatpak info --show-metadata "$app") || die "请先安装 $app"
entry=$(awk '/^\[/{app=($0=="[Application]")} app && /^command=/{print substr($0,9);exit}' <<< "$metadata")
[[ -n $entry && $entry != -* ]] || die '无法确定 Flatpak 应用入口'
permissions=$(flatpak info --show-permissions "$app")
while IFS= read -r setting; do
    case $setting in
        LD_LIBRARY_PATH="$dir"|LD_PRELOAD="$dir/w603e-wili-hevc62.so") ;;
        LD_LIBRARY_PATH=*|LD_PRELOAD=*) die '已有其他加载器设置，请先检查 LD_LIBRARY_PATH / LD_PRELOAD' ;;
    esac
done <<< "$permissions"

sandbox() {
    local mode=$1
    shift
    systemd-run --user --wait --pipe --quiet --expand-environment=no --setenv="FLATPAK_USER_DIR=$userdir" \
        /usr/bin/flatpak run --command=sh "$@" "$app" -ec "$(<sandbox-check.sh)" \
        w603e-check "$mode" "$dir" "$entry" "$digest" < probe-ffmpeg
}
# No filesystem permission grant, library installation or persistent override
# before probing. An existing HEVC interposer must not satisfy its own test.
sandbox check --unset-env=LD_PRELOAD --env=LD_LIBRARY_PATH="$dir" || die '预检失败，未改动已有覆盖层'
if [[ ${1:-} == --check ]]; then
    echo '预检通过，未写入私有库或覆盖层。'
    exit 0
fi

settings=(MESA_GL_VERSION_OVERRIDE=3.2 MESA_GLSL_VERSION_OVERRIDE=150
    LIBVA_DRIVER_NAME=rockchip LIBVA_DRIVERS_PATH="$dir" LD_LIBRARY_PATH="$dir"
    LD_PRELOAD="$dir/w603e-wili-hevc62.so")
current=$(flatpak override --user --show "$app")
changed=0
for setting in "${settings[@]}"; do
    grep -Fxq "$setting" <<< "$current" || changed=1
done
if [[ -d $dir && $changed == 0 && $upgrade == 0 ]]; then
    sandbox installed
    echo '现有适配验证通过，无需改写。'
    exit 0
fi

mkdir -p -- "$backup" "${dir%/*}"
work=$(mktemp -d "$backup/apply.XXXXXXXX")
stage= rollback=0 restore_va=0
cleanup() {
    local rc=$?
    if (( restore_va )); then
        mv -fT -- "$stage/old.so" "$dir/rockchip_drv_video.so"
        mv -fT -- "$stage/old.sums" "$dir/SHA256SUMS"
    fi
    if (( rollback )); then
        echo '应用验证失败，正在恢复本次写入前的 override。' >&2
        if [[ -f $work/original ]]; then
            cp -p -- "$work/original" "$ov" || { echo "请从 $work/original 恢复" >&2; exit 1; }
        else
            rm -f -- "$ov"
        fi
    fi
    if [[ -n $stage && -d $stage ]]; then
        rm -f -- "$stage"/{librockchip_mpp.so.1,rockchip_drv_video.so,w603e-wili-hevc62.so,SHA256SUMS,old.so,old.sums}
        rmdir -- "$stage"
    fi
    rm -f -- "$work/original"
    rmdir -- "$work"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [[ ! -d $dir ]]; then
    stage=$(mktemp -d "${dir%/*}/.w603e-vaapi.XXXXXXXX")
    cp -- "${libs[@]}" "$stage/"
    head -n "${#libs[@]}" SHA256SUMS > "$stage/SHA256SUMS"
    (cd "$stage" && sha256sum --quiet -c SHA256SUMS)
    mv -nT -- "$stage" "$dir"
    [[ ! -d $stage ]] || die '目标目录已发生变化，请重试'
    stage=
elif (( upgrade )); then
    stage=$(mktemp -d "${dir%/*}/.w603e-vaapi.XXXXXXXX")
    cp -p -- "$dir/rockchip_drv_video.so" "$stage/old.so"
    cp -p -- "$dir/SHA256SUMS" "$stage/old.sums"
    cp -- rockchip_drv_video.so "$stage/"
    head -n "${#libs[@]}" SHA256SUMS > "$stage/SHA256SUMS"
    restore_va=1
    mv -fT -- "$stage/rockchip_drv_video.so" "$dir/rockchip_drv_video.so"
    mv -fT -- "$stage/SHA256SUMS" "$dir/SHA256SUMS"
    (cd "$dir" && sha256sum "${libs[@]}" | cmp -s - SHA256SUMS)
fi
if (( changed )); then
    if [[ -f $ov ]]; then cp -p -- "$ov" "$work/original"; fi
    rollback=1
    flatpak override --user "${settings[@]/#/--env=}" "$app"
fi
sandbox installed
if (( changed )) && [[ ! -e $backup/before-vaapi && ! -e $backup/no-override ]]; then
    if [[ -f $work/original ]]; then
        cp -p -- "$work/original" "$backup/before-vaapi"
    else
        touch "$backup/no-override"
    fi
fi
rollback=0 restore_va=0
echo '已验证 wiliwili 私有硬解覆盖层。重新启动应用后生效。'
