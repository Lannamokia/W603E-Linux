#!/bin/sh
# Expand the root filesystem to fill its partition on boot (idempotent).
ROOT_DEV=$(findmnt -n -o SOURCE / 2>/dev/null)
[ -n "$ROOT_DEV" ] && [ -b "$ROOT_DEV" ] || exit 0
RESIZE=$(command -v resize2fs) || exit 0
SIZE=$(blockdev --getsize64 "$ROOT_DEV" 2>/dev/null) || exit 0
FSSIZE=$(dumpe2fs -h "$ROOT_DEV" 2>/dev/null | awk -F: '/^Block count:/{print $2}' | tr -d ' ')
BSSIZE=$(dumpe2fs -h "$ROOT_DEV" 2>/dev/null | awk -F: '/^Block size:/{print $2}' | tr -d ' ')
[ -n "$FSSIZE" ] && [ -n "$BSSIZE" ] || exit 0
FBYTES=$((FSSIZE * BSSIZE))
# Only resize when the partition is meaningfully larger than the filesystem
if [ "$SIZE" -gt $((FBYTES + 16777216)) ]; then
  "$RESIZE" "$ROOT_DEV" >/dev/null 2>&1 || true
fi
exit 0
