#!/usr/bin/env python3
"""Build low-slot B (0x800000) images for official-mod / 1.0.18 using low-slot TP header template."""
import hashlib, struct
from pathlib import Path
W=Path(__file__).resolve().parent; B=W/'backup'; S=Path('/Volumes/exchange/wta301-immortalwrt-nss/stock-review')
def md5(b): return hashlib.md5(b).hexdigest()
def be(b,o): return struct.unpack_from('>I',b,o)[0]
hdr_tpl=bytearray((B/'mtd13_firmware_bak.bin').read_bytes()[:0x20000])
for off,val in {0x48:0x700000,0x4c:0x40000,0x50:0x800000,0x54:0x20000,0x58:0x880000,0x5c:0x400000,0x60:0xfc0000,0x64:0xC00000}.items():
    assert be(hdr_tpl,off)==val, (hex(off),hex(be(hdr_tpl,off)),hex(val))
assert hdr_tpl[:8]==bytes.fromhex('0000010055aa9dd1')
assert bytes(hdr_tpl[0x90:0xa0]).hex()=='6a7785105b00d32ebf174f095ea51f32'
assert bytes(hdr_tpl[0x50:0x54])==bytes.fromhex('00800000')
print('low header md5_uboot:',bytes(hdr_tpl[0x90:0xa0]).hex())

def build(name, kernel, rootfs, outdir):
    outdir.mkdir(exist_ok=True)
    k=kernel; r=rootfs
    assert len(k)==0x400000 and k[:4]==b'\xd0\x0d\xfe\xed'
    assert len(r)==0xC00000 and r[:4]==b'hsqs'
    hdr=bytearray(hdr_tpl)
    md5p=md5(k+r)
    hdr[0xa0:0xb0]=bytes.fromhex(md5p)
    single=bytearray(b'\xff'*0x13C0000)
    single[0:0x20000]=hdr
    single[0x80000:0x480000]=k
    single[0x7c0000:0x13C0000]=r
    files={
      f'op_kernel_{name}_0x400000.bin':k,
      f'op_rootfs_{name}_0xc00000.bin':r,
      f'op_tphdr_low_{name}_0x20000.bin':bytes(hdr),
      f'op_single_low_{name}_0x800000.bin':bytes(single),
    }
    for n,b in files.items():
        (outdir/n).write_bytes(b)
        print(n, len(b), 'md5',md5(b),'sha256',hashlib.sha256(b).hexdigest())
    print('payload md5:',md5p)

k12=(B/'mtd5_kernel.bin').read_bytes()
r12m=(W/'out/rootfs_mod.squashfs').read_bytes(); r12m=r12m+b'\xff'*(0xC00000-len(r12m))
build('1.0.12mod', k12, r12m, W/'out-low')
k18=(S/'1.0.18_kernel.fit').read_bytes(); k18=k18+b'\xff'*(0x400000-len(k18))
r18=(S/'1.0.18_rootfs.bin').read_bytes()[:0xC00000]
build('1.0.18', k18, r18, W/'out-low')
