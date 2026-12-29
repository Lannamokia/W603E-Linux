#!/bin/bash
set -Eeuo pipefail
p=$(cd "$(dirname "$0")/.." && pwd -P)
w=$(realpath -e "$1")
out=$(realpath -e "$2")
[[ ${STEM:?} =~ ^W603E-V2-[A-Za-z0-9._+-]+$ && ! -e $out/$STEM.7z ]]
cd "$w/delivery"
test -s update.img
grep -q '^PASS: RKFW' ../checks/roundtrip.txt
cp "$p/tools/release/README_mesa16_zh-CN.txt" README_zh-CN.txt
awk -F '\t' 'BEGIN{print "package\tversion\tarchitecture\tstatus"} $4=="installed"{print; n++} END{exit (n<1000)}' ../checks/packages.tsv > packages.tsv
{
    printf 'Commit: %s\nTag: %s\nUTC: %s\n' "$COMMIT" "${TAG:-}" "$(date -u +%FT%TZ)"
    cat ../checks/roundtrip.txt
    echo 'Offline verification only; no cold boot test.'
} > BUILDINFO.txt
sha256sum update.img BUILDINFO.txt README_zh-CN.txt packages.tsv > SHA256SUMS.txt
sha256sum -c SHA256SUMS.txt
7zz a -t7z -mx=5 -m0=lzma2 -md=24m -mmt=4 -ms=off -bsp0 "$out/$STEM.7z" update.img BUILDINFO.txt README_zh-CN.txt packages.tsv SHA256SUMS.txt
cd "$out"
7zz t -bsp0 "$STEM.7z"
sha256sum "$STEM.7z" | tee "$STEM.7z.sha256"
