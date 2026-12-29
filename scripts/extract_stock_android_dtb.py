#!/usr/bin/env python3
"""Extract and decompile the stock Android DTBs from a Rockchip Android boot image."""
import argparse
import hashlib
import os
import re
import struct
import subprocess
import tempfile

FDT_MAGIC = b"\xd0\x0d\xfe\xed"


def find_fdts(data):
    found = []
    i = 0
    while True:
        j = data.find(FDT_MAGIC, i)
        if j < 0:
            break
        total = struct.unpack(">I", data[j + 4:j + 8])[0] if j + 8 <= len(data) else 0
        if 1000 < total < 5_000_000 and j + total <= len(data):
            blob = data[j:j + total]
            found.append((j, total, blob))
            i = j + total
            continue
        i = j + 1
    return found


def decompile(blob):
    with tempfile.NamedTemporaryFile(delete=False, suffix=".dtb") as tf:
        tf.write(blob)
        dtb_path = tf.name
    dts_path = dtb_path + ".dts"
    try:
        subprocess.run(["dtc", "-I", "dtb", "-O", "dts", "-o", dts_path, dtb_path],
                       check=True, stderr=subprocess.DEVNULL)
        return open(dts_path, encoding="utf-8", errors="replace").read()
    finally:
        for p in (dtb_path, dts_path):
            try:
                os.unlink(p)
            except FileNotFoundError:
                pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("boot_img")
    ap.add_argument("out_dir")
    ap.add_argument("--board-version", type=int, default=2,
                    help="board-version to decompile as the main DTS (default: 2)")
    args = ap.parse_args()

    out_dir = os.path.abspath(args.out_dir)
    dtb_dir = os.path.join(out_dir, "dtbs")
    os.makedirs(dtb_dir, exist_ok=True)

    data = open(args.boot_img, "rb").read()
    occurrences = find_fdts(data)
    uniq = {}
    order = []
    for oi, (off, size, blob) in enumerate(occurrences):
        h = hashlib.sha256(blob).hexdigest()
        if h not in uniq:
            uniq[h] = {"off": off, "size": size, "blob": blob, "sha256": h,
                       "occ": [oi]}
            order.append(h)
        else:
            uniq[h]["occ"].append(oi)

    selected = None
    lines = [
        f"source: {args.boot_img}",
        f"sha256: {hashlib.sha256(data).hexdigest()}",
        f"fdt_occurrences: {len(occurrences)}  unique: {len(order)}",
        "",
    ]
    for ui, h in enumerate(order):
        fd = uniq[h]
        dts = decompile(fd["blob"])
        bvs = sorted(set(int(m, 0) for m in re.findall(
            r"board-version\s*=\s*<(0x[0-9a-fA-F]+|\d+)>", dts)))
        bvtag = "-".join(f"v{b}" for b in bvs) if bvs else "nov"
        name = f"stock-dtb-{ui:02d}-board{bvtag}.dtb"
        fd["name"] = name
        fd["board_versions"] = bvs
        open(os.path.join(dtb_dir, name), "wb").write(fd["blob"])
        lines.append(f"{ui:02d} {name} size={fd['size']} sha256={h} "
                     f"board_versions={bvs}")
        if args.board_version in bvs and selected is None:
            selected = (fd, dts)

    lines.append("")
    lines.append("occurrences (in boot image order):")
    for oi, (off, size, blob) in enumerate(occurrences):
        h = hashlib.sha256(blob).hexdigest()
        lines.append(f"  #{oi:02d} off=0x{off:08x} size={size} -> "
                     f"{uniq[h]['name']} sha256={h}")

    if selected:
        fd, dts = selected
        dts_name = f"w603e-v{args.board_version}-stock-android.dts"
        open(os.path.join(out_dir, dts_name), "w").write(dts)
        lines.append("")
        lines.append(f"selected (board-version {args.board_version}): {fd['name']} "
                     f"offset=0x{fd['off']:x} size={fd['size']} sha256={fd['sha256']}")
        lines.append(f"dts: {dts_name}")
    open(os.path.join(out_dir, "MANIFEST.txt"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
