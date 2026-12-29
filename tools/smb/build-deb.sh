#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output=${1:-../../out}
mkdir -p "$output"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
install -Dm644 control "$tmp/DEBIAN/control"
chmod 755 "$tmp" "$tmp/DEBIAN"
install -Dm755 w603e-smb-connect "$tmp/usr/bin/w603e-smb-connect"
install -Dm644 w603e-smb-connect.desktop "$tmp/usr/share/applications/w603e-smb-connect.desktop"
export SOURCE_DATE_EPOCH=1798502400
dpkg-deb --root-owner-group -Zxz --build "$tmp" "$output/"
