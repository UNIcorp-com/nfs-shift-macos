#!/usr/bin/env python3
"""Extract the highest-resolution RT_ICON from a Windows PE (SHIFT.exe) into a macOS .icns."""
import os
import shutil
import struct
import subprocess
import sys
import tempfile


def parse_rsrc_icons(pe_path: str):
    with open(pe_path, "rb") as f:
        data = f.read()
    if data[:2] != b"MZ":
        return []
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_off:pe_off + 4] != b"PE\0\0":
        return []
    nsec = struct.unpack_from("<H", data, pe_off + 6)[0]
    opt_sz = struct.unpack_from("<H", data, pe_off + 20)[0]
    sec_off = pe_off + 24 + opt_sz
    rsrc = None
    secs = []
    for i in range(nsec):
        o = sec_off + i * 40
        name = data[o:o + 8].rstrip(b"\0").decode("latin1")
        vsz, va, rsz, raw = struct.unpack_from("<4I", data, o + 8)
        secs.append((va, vsz, raw, rsz))
        if name == ".rsrc":
            rsrc = (va, raw, rsz)
    if not rsrc:
        return []
    rva_base, raw_base, raw_sz = rsrc

    def rva_to_raw(rva):
        for va, vsz, raw, rsz in secs:
            if va <= rva < va + max(vsz, rsz):
                return raw + (rva - va)
        return None

    def read_dir(off):
        n_named, n_id = struct.unpack_from("<2H", data, raw_base + off + 12)
        entries = []
        for i in range(n_named + n_id):
            e_off = raw_base + off + 16 + i * 8
            ident, val = struct.unpack_from("<2I", data, e_off)
            is_dir = bool(val & 0x80000000)
            entries.append((ident, is_dir, val & 0x7FFFFFFF))
        return entries

    icons = []
    # Level 1: RT_ICON == 3
    for ident1, is_dir1, off1 in read_dir(0):
        if ident1 != 3 or not is_dir1:
            continue
        for _id2, is_dir2, off2 in read_dir(off1):
            if not is_dir2:
                continue
            for _id3, is_dir3, off3 in read_dir(off2):
                if is_dir3:
                    continue
                d_rva, d_sz = struct.unpack_from("<2I", data, raw_base + off3)
                d_raw = rva_to_raw(d_rva)
                if d_raw is not None and d_sz > 16:
                    blob = data[d_raw:d_raw + d_sz]
                    icons.append(blob)
    return icons


def build_icns(pe_path: str, out_icns: str) -> bool:
    icons = parse_rsrc_icons(pe_path)
    if not icons:
        return False

    # Prefer PNG icon, otherwise pick largest DIB and wrap as single-entry .ico for sips
    pngs = [b for b in icons if b[:8] == b"\x89PNG\r\n\x1a\n"]
    with tempfile.TemporaryDirectory() as tmp:
        master_png = os.path.join(tmp, "master.png")
        if pngs:
            best = max(pngs, key=len)
            with open(master_png, "wb") as f:
                f.write(best)
        else:
            best = max(icons, key=len)
            if len(best) < 40:
                return False
            bi_w, bi_h = struct.unpack_from("<2i", best, 4)
            w = abs(bi_w)
            h = abs(bi_h) // 2
            bpp = struct.unpack_from("<H", best, 14)[0]
            ico_path = os.path.join(tmp, "icon.ico")
            hdr = struct.pack("<3H", 0, 1, 1)
            ent = struct.pack(
                "<BBBBHHII",
                0 if w >= 256 else w,
                0 if h >= 256 else h,
                0,
                0,
                1,
                bpp,
                len(best),
                22,
            )
            with open(ico_path, "wb") as f:
                f.write(hdr + ent + best)
            r = subprocess.run(
                ["sips", "-s", "format", "png", ico_path, "--out", master_png],
                capture_output=True,
            )
            if r.returncode != 0 or not os.path.exists(master_png):
                return False

        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.makedirs(iconset, exist_ok=True)
        sizes = [
            (16, "icon_16x16.png"),
            (32, "icon_16x16@2x.png"),
            (32, "icon_32x32.png"),
            (64, "icon_32x32@2x.png"),
            (128, "icon_128x128.png"),
            (256, "icon_128x128@2x.png"),
            (256, "icon_256x256.png"),
            (512, "icon_256x256@2x.png"),
            (512, "icon_512x512.png"),
            (1024, "icon_512x512@2x.png"),
        ]
        for sz, name in sizes:
            dst = os.path.join(iconset, name)
            subprocess.run(
                ["sips", "-z", str(sz), str(sz), master_png, "--out", dst],
                capture_output=True,
                check=True,
            )
        r = subprocess.run(
            ["iconutil", "-c", "icns", iconset, "-o", out_icns],
            capture_output=True,
        )
        return r.returncode == 0 and os.path.exists(out_icns)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(2)
    ok = build_icns(sys.argv[1], sys.argv[2])
    sys.exit(0 if ok else 1)
