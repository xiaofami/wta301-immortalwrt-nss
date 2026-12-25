#!/usr/bin/env python3
"""Wrap stock 1.0.18 kernel+rootfs into a WTA301 high-slot A image (no content changes).
Keeps the existing 1.0.12 high-slot u-boot (md5 f56b29c9...) in the TP header.
"""
import hashlib, struct
from pathlib import Path
W = Path(__file__).resolve().parent
B = W / "backup"; S = Path("/Volumes/exchange/wta301-immortalwrt-nss/stock-review"); O = W / "out-1018"
O.mkdir(exist_ok=True)
def md5(b): return hashlib.md5(b).hexdigest()
def be(b,o): return struct.unpack_from(">I", b, o)[0]
k = (S / "1.0.18_kernel.fit").read_bytes()
assert k[:4] == b"\xd0\x0d\xfe\xed"
ts = struct.unpack_from(">I", k, 4)[0]
assert ts == len(k) and ts <= 0x400000
kpad = k + b"\xff" * (0x400000 - len(k))
r_raw = (S / "1.0.18_rootfs.bin").read_bytes()
assert r_raw[:4] == b"hsqs"
used = struct.unpack_from("<Q", r_raw, 0x28)[0]
assert used <= 0xC00000 <= len(r_raw)
assert set(r_raw[used:0xC00000]) == {0xff}, "unexpected non-FF padding in 1.0.18 rootfs"
rpad = r_raw[:0xC00000]
hdr = bytearray((B / "r1_mtd13_header_0x20000.bin").read_bytes())
assert hdr[:8] == bytes.fromhex("0000010055aa9dd1")
for off, val in {0x48:0x4700000,0x4c:0x40000,0x50:0x4800000,0x54:0x20000,0x58:0x4880000,0x5c:0x400000,0x60:0x4fc0000,0x64:0xC00000}.items():
    assert be(hdr, off) == val, (hex(off), hex(be(hdr,off)))
orig = bytes(hdr)
hdr[0xa0:0xb0] = bytes.fromhex(md5(kpad + rpad))
diffs = [i for i in range(len(hdr)) if hdr[i] != orig[i]]
assert all(0xa0 <= i < 0xb0 for i in diffs)
(O/"op_kernel_1.0.18_0x400000.bin").write_bytes(kpad)
(O/"op_rootfs_1.0.18_0xc00000.bin").write_bytes(rpad)
(O/"op_tphdr_high_1.0.18_0x20000.bin").write_bytes(hdr)
SINGLE = bytearray(b"\xff" * 0x13C0000)
SINGLE[0:0x20000] = hdr
SINGLE[0x80000:0x480000] = kpad
SINGLE[0x7c0000:0x13C0000] = rpad
(O/"op_single_high_1.0.18_0x4800000.bin").write_bytes(SINGLE)
print(f"1.0.18 kernel FIT totalsize=0x{ts:x} (pad {0x400000-len(k)} B); rootfs bytes_used=0x{used:x}, pad to 0xC00000")
print("header md5_uboot kept:", bytes(hdr[0x90:0xa0]).hex(), "new md5_payload:", md5(kpad+rpad))
for n in sorted(O.iterdir()):
    b=n.read_bytes(); print(f"{n.name}: {len(b)} B md5={md5(b)} sha256={hashlib.sha256(b).hexdigest()}")
