#!/bin/bash
# Only in the Mesa + Flatpak image. Do not install a Flatpak or any per-user override at build time.
set -Eeuo pipefail
trap 'echo "wiliwili rootfs: $LINENO $BASH_COMMAND" >&2' ERR
mode=${1:?install or check}
root=$(realpath -e "${2:?offline rootfs}")
here=$(cd "$(dirname "$0")" && pwd -P)
[[ $EUID == 0 && $root != / && -f $root/etc/debian_version && ( $mode == install || $mode == check ) ]]
name=W603E_V2_wiliwili_arm64_ABI62_auto_iq
bundle=$here/../../out/$name.tar.gz
expected=67f08991959112ad2f6c7eefc171e835be78507e0c9ad13a78b7720708fd4892
printf '%s  %s\n' "$expected" "$bundle" | sha256sum --quiet -c -
cd "$root"
lib=usr/local/lib/w603e-wiliwili
id=w603e-wiliwili-hwdec
files=(apply.sh sandbox-check.sh probe-ffmpeg librockchip_mpp.so.1 rockchip_drv_video.so w603e-wili-hevc62.so SHA256SUMS README_R2_zh-CN.txt)
if [[ $mode == install ]]; then
    [[ ! -e $lib && ! -L $lib ]]
    install -d -m755 "$lib"
    tar -xzf "$bundle" -C "$lib" --no-same-owner --strip-components=1 "${files[@]/#/$name/}"
    # Reject a stale standalone bundle when the common decoder changes.
    out=$(realpath -e "${3:?build directory on J:}")
    [[ $out == /mnt/j/* ]]
    mkdir "$out/wiliwili"
    bash "$here/build-va.sh" "$out/wiliwili"
    cmp "$out/wiliwili/rockchip_drv_video.so" "$lib/rockchip_drv_video.so"
    chmod 0644 "$lib"/*
    chmod 0755 "$lib"/apply.sh "$lib"/probe-ffmpeg
fi
[[ $(stat -c '%a:%u:%g' "$lib") == 755:0:0 && ! -L $lib ]]
for f in "${files[@]}"; do
    perm=644
    if [[ $f == apply.sh || $f == probe-ffmpeg ]]; then perm=755; fi
    [[ -f $lib/$f && ! -L $lib/$f && $(stat -c '%a:%u:%g' "$lib/$f") == "$perm:0:0" ]]
    tar -xOzf "$bundle" "$name/$f" | cmp - "$lib/$f"
done
(cd "$lib" && sha256sum --quiet -c SHA256SUMS)
cmp "$here/apply.sh" "$lib/apply.sh"
cmp "$here/sandbox-check.sh" "$lib/sandbox-check.sh"
bash -n "$lib/apply.sh"
dash -n "$lib/sandbox-check.sh"
put() {
    local src=$1 path=$2 perm=$3 owner=$4
    [[ ! -L $path ]]
    if [[ $mode == install ]]; then install -Dm"$perm" -o "${owner%:*}" -g "${owner#*:}" "$here/$src" "$path"; fi
    cmp "$here/$src" "$path"
    [[ $(stat -c '%a:%u:%g' "$path") == "$perm:$owner" ]]
}
put "$id" "usr/local/bin/$id" 755 0:0
put "$id.desktop" "usr/share/applications/$id.desktop" 644 0:0
put "$id.desktop" "home/w603e/Desktop/$id.desktop" 755 1000:1000
put "$id.desktop" "etc/skel/Desktop/$id.desktop" 755 0:0
# The stock Loader icon also lives here. Keep Plasma on that desktop even on
# first login in zh_CN; xdg-user-dirs fills in the remaining localized folders.
put desktop.dirs home/w603e/.config/user-dirs.dirs 600 1000:1000
put desktop.dirs etc/skel/.config/user-dirs.dirs 600 0:0
[[ -x usr/bin/flatpak && -x usr/bin/systemd-run && -x usr/bin/xdg-user-dir && -x usr/bin/python3 ]]
[[ ! -e home/w603e/.var && ! -e etc/skel/.var && ! -e var/lib/flatpak/overrides/cn.xfangfang.wiliwili ]]
chroot . /usr/bin/desktop-file-validate "/usr/share/applications/$id.desktop"
grep -Fxq "Exec=/usr/local/bin/$id" "$here/$id.desktop"
chroot --userspec=1000:1000 . /usr/bin/env HOME=/home/w603e LC_ALL=C.UTF-8 /usr/bin/python3 -IB -c '
import runpy
m = runpy.run_path("/usr/local/bin/w603e-wiliwili-hwdec", run_name="hwdec")
assert m["APPLY"] == "/usr/local/lib/w603e-wiliwili/apply.sh"
assert m["APP"] == "cn.xfangfang.wiliwili"
assert m["Gtk"].get_major_version() == 3
'
echo 'PASS: wiliwili desktop launcher, GTK3, private ABI62 bundle, no pre-applied overrides'
