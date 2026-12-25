#!/usr/bin/env python3
"""Build official 1.0.12 rootfs-mod A-slot files from stock backups.
No device I/O. High-slot geometry (0x4800000) / Dec-2023 1.0.12 stock kernel+u-boot.
"""
import hashlib, os, struct, sys
from pathlib import Path

W = Path(__file__).resolve().parent
B = W / "backup"
O = W / "out"

def be32(b, off): return struct.unpack_from(">I", b, off)[0]
def put32(b, off, v): struct.pack_into(">I", b, off, v)
def md5(b): return hashlib.md5(b).hexdigest()

kernel = (B / "mtd5_kernel.bin").read_bytes()
assert len(kernel) == 0x400000 and kernel[:4] == b"\xd0\x0d\xfe\xed"
fit_ts = struct.unpack_from(">I", kernel, 4)[0]
assert fit_ts <= len(kernel) and set(kernel[fit_ts:]) == {0xff}
rootfs = (O / "rootfs_mod.squashfs").read_bytes()
assert rootfs[:4] == b"hsqs"
used = struct.unpack_from("<Q", rootfs, 0x28)[0]
assert used <= len(rootfs) <= 0xC00000
rpad = rootfs + b"\xff" * (0xC00000 - len(rootfs))
kpad = kernel  # already 0x400000 with 0xFF padding

hdr = bytearray((B / "r1_mtd13_header_0x20000.bin").read_bytes())
assert len(hdr) == 0x20000
assert hdr[:8] == bytes.fromhex("0000010055aa9dd1")
expect = {0x48: 0x4700000, 0x4c: 0x40000, 0x50: 0x4800000, 0x54: 0x20000,
          0x58: 0x4880000, 0x5c: 0x400000, 0x60: 0x4fc0000, 0x64: 0xC00000}
for off, val in expect.items():
    got = be32(hdr, off)
    assert got == val, (hex(off), hex(got), hex(val))
orig = bytes(hdr)
md5_uboot = bytes(hdr[0x90:0xa0]).hex()
assert md5_uboot == "6a7785105b00d32ebf174f095ea51f32", md5_uboot
md5_payload = md5(kpad + rpad)
hdr[0xa0:0xb0] = bytes.fromhex(md5_payload)
diffs = [i for i in range(len(hdr)) if hdr[i] != orig[i]]
assert all(0xa0 <= i < 0xb0 for i in diffs)

# outputs
(O / "op_kernel_1.0.12_0x400000.bin").write_bytes(kpad)
(O / "op_rootfs_mod_0xc00000.bin").write_bytes(rpad)
(O / "op_tphdr_high_0x20000.bin").write_bytes(hdr)

# one-shot high-slot image from 0x4800000..0x5bc0000 (0x13c0000)
SINGLE = bytearray(b"\xff" * 0x13C0000)
SINGLE[0:0x20000] = hdr
SINGLE[0x80000:0x80000+0x400000] = kpad
SINGLE[0x7c0000:0x7c0000+0xC00000] = rpad
sp = O / "op_single_high_0x4800000.bin"
sp.write_bytes(SINGLE)

def checksum(p):
    d = Path(p).read_bytes()
    return len(d), md5(d), hashlib.sha256(d).hexdigest()

print(f"kernel FIT totalsize=0x{fit_ts:x}, rootfs used=0x{used:x} ({used} B), compressed={len(rootfs)} B, margin={0xC00000-len(rootfs)} B")
print(f"header tphdr geom high; md5_uboot(f56b..)= {md5_uboot}; old_payload= {bytes(orig[0xa0:0xb0]).hex()}; new_payload= {md5_payload}; diff_bytes={len(diffs)}")
for name in ["op_tphdr_high_0x20000.bin", "op_kernel_1.0.12_0x400000.bin", "op_rootfs_mod_0xc00000.bin", "op_single_high_0x4800000.bin"]:
    n, m, s = checksum(O / name)
    print(f"{name}: {n} B md5={m} sha256={s}")
