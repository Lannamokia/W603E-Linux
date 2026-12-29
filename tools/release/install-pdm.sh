#!/bin/bash
# W603E V2 RC1: install only the PDM UCM profile and the per-source preamp.
set -euo pipefail
cd "$(dirname "$0")"
[[ $EUID == 0 ]] || { echo 'Run: sudo bash install.sh' >&2; exit 1; }
grep -zqxF 'zte,w603e-mh' /proc/device-tree/compatible || { echo 'Not W603E V2' >&2; exit 1; }
[[ -d /proc/asound/rockchippdmmica && -s /etc/wireplumber/wireplumber.conf.d/60-w603e-audio.conf ]] || { echo 'RC1 audio v3 and PDM required' >&2; exit 1; }
sha256sum -c SHA256SUMS
files=(usr/share/alsa/ucm2/Rockchip/pdm-w603e/HiFi.conf
       usr/share/alsa/ucm2/conf.d/simple-card/rockchip,pdm-mic-array.conf
       etc/wireplumber/wireplumber.conf.d/61-w603e-pdm.conf)
for f in "${files[@]}"; do
    [[ -f $f && ! -L $f && ! -L /$f ]] || exit 1
    if [[ -e /$f ]]; then cmp "$f" "/$f" || { echo "Local change: /$f; refusing to overwrite" >&2; exit 1; }; fi
done
for f in "${files[@]}"; do install -Dm0644 "$f" "/$f"; done
echo 'Log out and back in to apply. Input: Internal Microphone (PDM).'
