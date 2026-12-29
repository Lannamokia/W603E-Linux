#!/bin/bash
# Private network, PID and mount namespaces; fixture binaries are NOT installed.
set -Eeuo pipefail
export LC_ALL=C
[[ $EUID == 0 ]]
if [[ $$ != 1 ]]; then
    exec unshare -mnpf --mount-proc --propagation private bash "$0" "$@"
fi
[[ $(ip -o link show | wc -l) == 1 && -z $(ip route show) ]]
ulimit -c 0
D=/root/work/w603e-mesa16
F=$D/smb-fixture
# Extract, but do not install or start, Debian's amd64 packages first:
#   cd /root/work/w603e-mesa16/smb-fixture/debs
#   apt-get download samba samba-common samba-libs libldb2 liblmdb0 libtalloc2 libtdb1 libtevent0t64 liburing2 libwbclient0
#   for pkg in *.deb; do dpkg-deb -x "$pkg" ../srv; done
[[ -x $F/srv/usr/sbin/smbd ]]
T=$(mktemp -d /tmp/kio-mesa16.XXXXXXXX)
mount -t tmpfs -o mode=0755,size=128M tmpfs "$T"
mkdir "$T"/{lock,state,cache,pid,private,share,root,work,upper,lower}
ip link set lo up
[[ $(ip -o link show | wc -l) == 1 ]]
if [[ -n ${1:-} ]]; then
    mount -t ext4 -o loop,ro,noload "$1" "$T/lower"
else
    mount --bind "$D/rootfs" "$T/lower"
fi
mount -t overlay -o lowerdir="$T/lower",upperdir="$T/upper",workdir="$T/work" overlay "$T/root"
R=$T/root
mount -t proc proc "$R/proc"
mkdir -p "$R/run/user/1000" "$R/tmp/home"
chown 1000:1000 "$R/run/user/1000" "$R/tmp/home"
chmod 0700 "$R/run/user/1000"
if [[ ! -s $R/etc/machine-id ]]; then systemd-id128 new > "$R/etc/machine-id"; fi
chown 65534:65534 "$T/share"
chmod 0770 "$T/share"
runuser -u nobody -- touch "$T/share/check"
printf 'W603E Mesa16 Samba read test\n' > "$T/share/hello.txt"
cat > "$T/smb.conf" <<EOF
[global]
    server role = standalone server
    netbios name = W603ETEST
    interfaces = 127.0.0.1/8
    bind interfaces only = yes
    server min protocol = SMB3_00
    map to guest = Bad User
    guest account = nobody
    printing = bsd
    load printers = no
    printcap name = /dev/null
    disable spoolss = yes
    lock directory = $T/lock
    state directory = $T/state
    cache directory = $T/cache
    pid directory = $T/pid
    private dir = $T/private
    log file = $T/daemon.log
    ncalrpc dir = $T/lock/ncalrpc
    rpc start on demand helpers = no
[fixture]
    path = $T/share
    guest ok = yes
    read only = no
    guest only = yes
    force user = nobody
EOF
libs=$F/srv/usr/lib/x86_64-linux-gnu
LD_LIBRARY_PATH="$libs:$libs/samba" setsid "$F/srv/usr/sbin/smbd" -F --no-process-group -s "$T/smb.conf" -d 5 > "$T/server.log" 2>&1 &
pid=$!
trap 'rc=$?; if ((rc)); then grep -iE "denied|error|upload|permission|fail" "$T/daemon.log" | tail -30 || :; tail -n 15 "$T/server.log" "$T/daemon.log" || :; fi; kill "$pid" 2>/dev/null || :; exit $rc' EXIT
for i in {1..30}; do if ss -ltn | grep -q '127.0.0.1:445 '; then break; fi; sleep 0.1; done
ss -ltn | grep '127.0.0.1:445 '
client() { timeout 30 chroot --userspec=1000:1000 "$R" /usr/bin/env -i USER=w603e HOME=/tmp/home PATH=/usr/bin:/bin LC_ALL=C.UTF-8 QT_QPA_PLATFORM=offscreen XDG_RUNTIME_DIR=/run/user/1000 "$@"; }
client /usr/bin/smbclient -N //127.0.0.1/fixture -c 'get hello.txt /tmp/home/from-smbclient'
cmp "$T/share/hello.txt" "$R/tmp/home/from-smbclient"
echo 'PASS: SMB3 smbclient read'
client /usr/bin/dbus-run-session -- /usr/bin/kioclient --noninteractive copy smb://127.0.0.1/fixture/hello.txt file:///tmp/home/from-kio
cmp "$T/share/hello.txt" "$R/tmp/home/from-kio"
echo 'PASS: SMB3 KIO read (ARM64, isolated localhost only)'
client /usr/bin/dbus-run-session -- /usr/bin/kioclient --noninteractive copy file:///tmp/home/from-kio smb://127.0.0.1/fixture/upload.txt
cmp "$T/share/hello.txt" "$T/share/upload.txt"
echo 'PASS: SMB3 KIO write and byte-for-byte comparison (temporary share only)'
