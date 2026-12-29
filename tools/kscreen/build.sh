#!/bin/bash
set -euo pipefail
# Rebuild only the two KScreen entry points. No installation, chroot edits or image build.
R=$(realpath -e "${1:-/root/work/w603e-mesa16/rootfs}")
D=${2:-/mnt/j/w603e-mesa16c/checks/kscreen-src}
P=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$D/devcache"
D=$(realpath -e "$D")
S=$(mktemp -d /dev/shm/w603e-kscreen.XXXXXXXX)
trap 'rm -rf -- "$S"' EXIT
cd "$D"
fetch() {
    local sha=$1 name=$2 url=$3
    if [[ ! -f $name ]]; then
        curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' "https://deb.debian.org/debian/$url" -o "$S/download"
        echo "$sha  $S/download" | sha256sum --quiet -c -
        cp "$S/download" "$name"
    fi
    echo "$sha  $name" | sha256sum --quiet -c -
}
fetch c1739bee79f199ae9908a6d04d53ed1038fa8db7c915b0adae68baf6135e518d kscreen.tar.xz pool/main/k/kscreen/kscreen_6.3.6.orig.tar.xz
while read -r sha name url; do
    fetch "$sha" "devcache/$name" "$url"
    dpkg-deb -x "devcache/$name" "$S/dev"
done <"$P/trixie-arm64.lock"
tar xJf kscreen.tar.xz --strip-components=1 -C "$S"
patch -d "$S" -p1 <"$P/kscreen-6.3.6.patch"
cp "$P/w603emirror.h" "$S/common/"
B=$D/obj
mkdir -p "$B"; cd "$B"
Q=$S/dev/usr/lib/qt6
I=$S/dev/usr/include
L=$R/usr/lib/aarch64-linux-gnu
T=$I/aarch64-linux-gnu/qt6
flags=(-I"$T" -I"$T"/{QtCore,QtDBus,QtGui,QtQuick,QtQml,QtNetwork,QtOpenGL,QtWidgets} -I"$I" -I"$I/Plasma" -I"$I/KF6" -I"$I/KF6"/{KScreen,KI18n,KWindowSystem,KCoreAddons,KConfig,KConfigCore,KConfigGui,KPackage} -I"$S/osd" -I"$B" -DQT_NO_DEBUG -DQT_CORE_LIB -DQT_GUI_LIB -DQT_QML_LIB -DQT_QUICK_LIB -DQT_DBUS_LIB -DQT_NETWORK_LIB)
runqt() { local tool=$1; shift; qemu-aarch64-static -L "$R" "$Q/$tool" "$@"; }
runqt bin/qdbusxml2cpp -a osdserviceadaptor -i osdmanager.h -l KScreen::OsdManager "$S/osd/org.kde.kscreen.osdService.xml"
for f in "$S/osd/osd" "$S/osd/osdmanager" "$S/common/osdaction" "$S/plasmoid/kscreenapplet" "$B/osdserviceadaptor"; do runqt libexec/moc "${flags[@]}" "$f.h" -o "moc_${f##*/}.cpp"; done
runqt libexec/moc "${flags[@]}" "$S/plasmoid/kscreenapplet.cpp" -o kscreenapplet.moc
runqt libexec/rcc -name qml -o qrc_qml.cpp "$S/osd/qml.qrc"
cc=(aarch64-linux-gnu-g++ -std=c++20 -O2 -ffile-prefix-map="$S"=kscreen -ffile-prefix-map="$B"=build -fPIC -fvisibility=hidden -fstack-protector-strong -D_FORTIFY_SOURCE=2 "${flags[@]}")
pids=()
for f in "$S/osd/"{main,osd,osdmanager}.cpp "$S/common/osdaction.cpp" "$S/plasmoid/kscreenapplet.cpp" osdserviceadaptor.cpp moc_osdserviceadaptor.cpp qrc_qml.cpp; do
  name=$(basename "$f" .cpp)
  "${cc[@]}" -c "$f" -o "$name.o" >"$name.buildlog" 2>&1 & pids+=($!)
done
ret=0
for p in "${pids[@]}"; do wait "$p" || ret=1; done
cat ./*.buildlog
(( ret == 0 )) || exit 1
libs=(-L"$L" -Wl,-rpath-link,"$L:$L/libproxy" -Wl,-z,relro,-z,now,-z,defs,--as-needed -l:libKF6Screen.so.8 -l:libKF6I18n.so.6 -l:libQt6Qml.so.6 -l:libQt6Gui.so.6 -l:libQt6Core.so.6)
aarch64-linux-gnu-g++ -pie -o w603e-kscreen-osd main.o osd.o osdmanager.o osdaction.o osdserviceadaptor.o moc_osdserviceadaptor.o qrc_qml.o "${libs[@]}" -l:libQt6Quick.so.6 -l:libQt6DBus.so.6 -l:libLayerShellQtInterface.so.6 -l:libKF6WindowSystem.so.6
aarch64-linux-gnu-g++ -shared -o org.kde.kscreen.so kscreenapplet.o osdaction.o "${libs[@]}" -l:libQt6DBus.so.6 -l:libPlasma.so.6 -l:libKF6CoreAddons.so.6 -l:libKF6ConfigCore.so.6
aarch64-linux-gnu-strip --strip-unneeded w603e-kscreen-osd org.kde.kscreen.so
sha256sum org.kde.kscreen.so w603e-kscreen-osd
