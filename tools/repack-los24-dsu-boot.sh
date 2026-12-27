#!/usr/bin/env bash
# Repack tmpdev/ack7.3/boot-los24-dsu.img from fresh ACK 7.3 Image, DTB, and
# desktop-ramdisk .ko modules while preserving the 5 LineageOS 24 DSU ramdisk
# files (init.stock, hsh, first_stage_ramdisk/fstab.*).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DSU_IMG="$ROOT/tmpdev/ack7.3/boot-los24-dsu.img"
DESK_RD="$ROOT/tmpdev/ack7.3/desktop-ramdisk"
IMG_IN="$ROOT/out/ack-7.3/arch/arm64/boot/Image"
DTB_IN="$ROOT/tmpdev/ack7.3/boot-ack73-routeA.sym.dtb"
DSU_RD_GZ="$ROOT/tmpdev/ack7.3/los24-dsu-ramdisk-ack73.cpio.gz"

python3 - "$DSU_IMG" "$DESK_RD" "$DSU_RD_GZ" <<'PY'
import os, shutil, struct, subprocess, sys, tempfile

dsu_img, desk_rd, out_gz = sys.argv[1:4]
data = open(dsu_img, "rb").read()
ksize = struct.unpack_from("<I", data, 8)[0]
rsize = struct.unpack_from("<I", data, 16)[0]
page = struct.unpack_from("<I", data, 36)[0]
r_off = page + ((ksize + page - 1) // page) * page

with tempfile.TemporaryDirectory() as td:
    old_rd = os.path.join(td, "old")
    new_rd = os.path.join(td, "new")
    os.makedirs(old_rd)
    open(os.path.join(td, "old.cpio.gz"), "wb").write(data[r_off:r_off+rsize])
    subprocess.check_call("gzip -dc ../old.cpio.gz | cpio -idmu 2>/dev/null", shell=True, cwd=old_rd)

    shutil.copytree(desk_rd, new_rd, symlinks=True)
    for rel in [
        "init.stock",
        "hsh",
        "first_stage_ramdisk/fstab.default",
        "first_stage_ramdisk/fstab.hardened",
        "first_stage_ramdisk/fstab.qcom",
    ]:
        shutil.copy2(os.path.join(old_rd, rel), os.path.join(new_rd, rel))

    subprocess.check_call(
        f"find . | cpio -o -H newc 2>/dev/null | gzip -9 > {out_gz}",
        shell=True,
        cwd=new_rd,
    )
PY

cd "$ROOT/tmpdev"
KERNEL_IMAGE="$IMG_IN" python3 mkimg.py "$DTB_IN" "$DSU_IMG" "" "$DSU_RD_GZ"
md5sum "$DSU_IMG"
