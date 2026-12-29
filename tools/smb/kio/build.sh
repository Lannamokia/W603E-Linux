#!/bin/bash
set -euo pipefail
# The object glob determines ELF layout. Never inherit the desktop collation.
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
D=/mnt/j/w603e-build-cache/mesa16/kio-build
R=/root/work/w603e-mesa16/rootfs
mkdir -p "$D/devcache"
cd "$D"
if [[ ! -f upstream.tar.xz ]]; then
    curl -fLsS --max-time 60 --proto '=https' https://deb.debian.org/debian/pool/main/k/kio-extras/kio-extras_25.04.3.orig.tar.xz -o upstream.tar.xz
fi
echo 'f0b630639e4766ce85b9f8444b5b877fc3b40e09ec2fceb0d961eff4914d3fc8  upstream.tar.xz' | sha256sum --quiet -c -
s=$(mktemp -d /dev/shm/w603e-kio.XXXXXXXX)
trap 'rm -rf -- "$s"' EXIT
tar xJf upstream.tar.xz -C "$s" --strip-components=2 --wildcards '*/smb/*'
while read -r sha file path; do
    if [[ ! -e devcache/$file ]]; then
        if [[ -f /mnt/j/w603e-mesa16c/checks/kscreen-src/devcache/$file ]]; then
            cp "/mnt/j/w603e-mesa16c/checks/kscreen-src/devcache/$file" devcache/
        else
            curl -fLsS --max-time 45 --proto '=https' "https://deb.debian.org/debian/$path" -o "devcache/$file"
        fi
    fi
    echo "$sha  devcache/$file" | sha256sum --quiet -c -
    dpkg-deb -x "devcache/$file" "$s/dev"
done < "$here/build.lock"
cd "$s"
patch -p1 --fuzz=0 < "$here/login.patch"
printf '#define HAVE_READDIRPLUS2 1\n#define HAVE_UTIME_H 1\n' >config-smb.h
touch config-runtime.h
printf '#pragma once\n#include <QLoggingCategory>\nQ_DECLARE_LOGGING_CATEGORY(KIO_SMB_LOG)\n' >smb-logsettings.h
printf '#include "smb-logsettings.h"\nQ_LOGGING_CATEGORY(KIO_SMB_LOG, "kf.kio.workers.smb", QtWarningMsg)\n' >smb-logsettings.cpp
I=$s/dev/usr/include; T=$I/aarch64-linux-gnu/qt6; L=$R/usr/lib/aarch64-linux-gnu
flags=(-I. -I"$s/dev/usr/lib/aarch64-linux-gnu/qt6/mkspecs/linux-g++" -I"$T" -I"$T"/{QtCore,QtGui,QtNetwork,QtDBus,QtWidgets,QtXml} -I"$I" -I"$I"/{KDSoapClient-Qt6,KDSoapWSDiscoveryClient,samba-4.0,KF6} -I"$I/KF6"/{KConfig,KConfigCore,KIOCore,KIO,KCoreAddons,KI18n,KDNSSD,KService} -DQT_NO_DEBUG -DQT_CORE_LIB -DQT_NETWORK_LIB)
moc(){ qemu-aarch64-static -L "$R" "$s/dev/usr/lib/qt6/libexec/moc" "${flags[@]}" "$@"; }
for n in kio_smb dnssddiscoverer smbcdiscoverer wsdiscoverer; do moc "$n.h" -o "moc_$n.cpp"; done
for n in kio_smb wsdiscoverer; do moc "$n.cpp" -o "$n.moc"; done
compile(){ aarch64-linux-gnu-g++ -std=c++20 -O2 -ffile-prefix-map="$s"=smb -fPIC -fvisibility=hidden -fstack-protector-strong -D_FORTIFY_SOURCE=2 '-DTRANSLATION_DOMAIN="kio6_smb"' "${flags[@]}" -c "$1"; }
pids=(); rc=0
for f in *.cpp; do [[ $f == moc_* ]] && continue; compile "$f" >"$f.log" 2>&1 & pids+=($!); if (( ${#pids[@]} >= 5 )); then wait "${pids[0]}" || rc=1; pids=("${pids[@]:1}"); fi; done
for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
cat ./*.log; ((rc==0)) || exit 1
aarch64-linux-gnu-g++ -shared -o smb.so ./*.o -L"$L" -Wl,-rpath-link,"$L:$L/samba:$L/libproxy" -Wl,-z,relro,-z,now,-z,defs,--as-needed -l:libKF6KIOCore.so.6 -l:libKF6CoreAddons.so.6 -l:libKF6I18n.so.6 -l:libKF6ConfigCore.so.6 -l:libsmbclient.so.0 -l:libKF6DNSSD.so.6 -l:libKDSoapWSDiscoveryClient.so.0 -l:libkdsoap-qt6.so.2 -l:libQt6Network.so.6 -l:libQt6Core.so.6 -pthread
aarch64-linux-gnu-strip --strip-unneeded smb.so
mkdir -p "$D/plugin/kf6/kio"; cp smb.so "$D/plugin/kf6/kio/"; sha256sum smb.so
