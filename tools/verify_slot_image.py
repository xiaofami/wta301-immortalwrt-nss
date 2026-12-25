#!/usr/bin/env python3
"""Validate a WTA301 single-slot image the same way factory first-stage u-boot does.

Usage:
    python3 tools/verify_slot_image.py --image SLOT.bin --template MTD13_HEADER.bin \
        [--slot low|high]

SLOT.bin is the 0x13C0000 one-shot image (tphdr @0, kernel @0x80000, rootfs @0x7C0000).
MTD13_HEADER.bin is the first 0x20000 bytes of the target device's /dev/mtd13
(the inactive slot's own header). The script checks:
  * image size is 0x13C0000
  * header differs from the target header only in +0xa0..+0xaf (16 bytes)
  * header geometry matches the requested slot (low=image_1 / high=image_2)
  * +0x90 equals the target slot's existing u-boot md5 (copied from template)
  * +0xa0 == md5(kernel[4 MiB] || rootfs[12 MiB])
  * kernel region starts with FIT magic (d00dfeed), rootfs with hsqs
  * FIT totalsize <= 0x400000 and SquashFS bytes_used <= 0xC00000
Exit code 0 = PASS, 1 = FAIL.
"""
import argparse
import hashlib
import struct
import sys
from pathlib import Path

EXPECTED_GEOM = {
    "low": {0x48: 0x00700000, 0x4C: 0x40000, 0x50: 0x00800000, 0x54: 0x20000,
            0x58: 0x00880000, 0x5C: 0x400000, 0x60: 0x00FC0000, 0x64: 0xC00000},
    "high": {0x48: 0x04700000, 0x4C: 0x40000, 0x50: 0x04800000, 0x54: 0x20000,
             0x58: 0x04880000, 0x5C: 0x400000, 0x60: 0x04FC0000, 0x64: 0xC00000},
}
UBOOT_MD5_INACTIVE = "6a7785105b00d32ebf174f095ea51f32"


def be32(data, off):
    return struct.unpack_from(">I", data, off)[0]


def md5(data):
    return hashlib.md5(data).digest()


def fail(msg):
    print("FAIL:", msg)
    return 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--image", required=True)
    ap.add_argument("--template", required=True, help="first 0x20000 of target device's mtd13")
    ap.add_argument("--slot", choices=["low", "high"], required=True)
    args = ap.parse_args()

    img = Path(args.image).read_bytes()
    tpl = Path(args.template).read_bytes()[:0x20000]
    if len(tpl) != 0x20000:
        return fail(f"template is only {len(tpl)} bytes (need 0x20000)")
    if len(img) != 0x13C0000:
        return fail(f"image size {len(img)} != 0x13C0000")
    hdr, k, r = img[:0x20000], img[0x80000:0x480000], img[0x7C0000:0x13C0000]
    diffs = [i for i in range(0x20000) if hdr[i] != tpl[i]]
    if not diffs:
        print("note: header is identical to template (payload md5 may be unchanged)")
    elif not all(0xA0 <= i < 0xB0 for i in diffs):
        bad = [hex(i) for i in diffs if not (0xA0 <= i < 0xB0)]
        return fail(f"header differs from target template outside +0xa0..+0xaf: {bad[:8]}")
    print("template check: only +0xa0..+0xaf changed (or identical):", len(diffs), "bytes")
    geom = {o: be32(hdr, o) for o in (0x48, 0x4C, 0x50, 0x54, 0x58, 0x5C, 0x60, 0x64)}
    for o, want in EXPECTED_GEOM[args.slot].items():
        if geom[o] != want:
            return fail(f"geom +{o:#x} = {geom[o]:#x}, expected {want:#x}")
    print(f"geometry: OK ({args.slot} slot):", {hex(k): hex(v) for k, v in geom.items()})
    if hdr[:8] != bytes.fromhex("0000010055aa9dd1"):
        return fail(f"unexpected tphdr magic {hdr[:8].hex()}")
    ub_md5 = hdr[0x90:0xA0].hex()
    if ub_md5 != UBOOT_MD5_INACTIVE:
        return fail(f"+0x90 = {ub_md5}, expected inactive-slot u-boot md5 {UBOOT_MD5_INACTIVE}")
    if tpl[0x90:0xA0].hex() != ub_md5:
        return fail("template +0x90 does not equal image +0x90")
    print("u-boot md5 (+0x90): OK", ub_md5)
    payload = md5(k + r).hex()
    if payload != hdr[0xA0:0xB0].hex():
        return fail(f"+0xa0 mismatch: header={hdr[0xA0:0xB0].hex()} calc={payload}")
    print("payload md5 (+0xa0): OK", payload, "(kernel 4 MiB || rootfs 12 MiB)")
    if k[:4] != b"\xd0\x0d\xfe\xed":
        return fail("kernel region does not start with FIT magic")
    fit_total = struct.unpack_from(">I", k, 4)[0]
    if fit_total > 0x400000:
        return fail(f"FIT totalsize {fit_total:#x} > 0x400000")
    print(f"kernel FIT: totalsize={fit_total:#x} OK")
    if r[:4] != b"hsqs":
        return fail("rootfs region does not start with SquashFS magic")
    used = struct.unpack_from("<Q", r, 0x28)[0]
    if used > 0xC00000:
        return fail(f"SquashFS bytes_used {used:#x} > 0xC00000")
    print(f"rootfs SquashFS: bytes_used={used:#x} OK")
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
