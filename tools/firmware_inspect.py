#!/usr/bin/env python3
"""Inspect TP-Link WTA301 official 55AA4C5E firmware containers.

Usage:
    python3 tools/firmware_inspect.py FIRMWARE.bin [--extract DIR] [--json]

The container layout used by all known WTA301 official packages:
    0x000000  512-byte container header (magic 55 AA 4C 5E)
    0x000200  LZMA-Alone compressed secondary u-boot (0x60000 bytes)
    0x060200  kernel FIT (FDT), padded to 0x460200
    0x460200  rootfs SquashFS
"""
import argparse
import hashlib
import json
import lzma
import struct
import sys
from datetime import datetime, timezone
from pathlib import Path


def be32(data, off):
    return struct.unpack_from(">I", data, off)[0]


def md5(data):
    return hashlib.md5(data).hexdigest()


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def parse_fit(data):
    magic, totalsize, off_struct, off_strings = struct.unpack_from(">4I", data, 0)
    if magic != 0xD00DFEED:
        raise ValueError("not a FIT/FDT image (bad magic)")
    p = off_struct
    depth = 0
    path = []
    fdt = {}
    kernel = None
    configs = {}
    default = None
    while True:
        tok = struct.unpack_from(">I", data, p)[0]
        p += 4
        if tok == 1:  # BEGIN_NODE
            end = data.index(b"\0", p)
            name = data[p:end].decode(errors="replace")
            p = (end + 4) & ~3
            depth += 1
            path = path[: depth - 1] + [name]
        elif tok == 2:  # END_NODE
            depth -= 1
            path = path[:depth]
        elif tok == 3:  # PROP
            ln, off = struct.unpack_from(">II", data, p)
            p += 8
            val = data[p : p + ln]
            p = (p + ln + 3) & ~3
            end = data.index(b"\0", off_strings + off)
            pname = data[off_strings + off : end].decode(errors="replace")
            if pname == "data" and path:
                node = path[-1]
                if node == "kernel@1":
                    kernel = val
                elif node.startswith("fdt@"):
                    fdt[node] = md5(val)
            elif len(path) == 3 and path[0] == "" and path[1] == "configurations" and path[2].startswith("config@"):
                try:
                    text = val.rstrip(b"\0").decode()
                except Exception:
                    text = val.hex()
                configs.setdefault(path[2], {})[pname] = text
            elif len(path) == 2 and path[0] == "" and path[1] == "configurations" and pname == "default":
                default = val.rstrip(b"\0").decode()
        elif tok == 9:  # END
            break
        else:
            raise ValueError(f"unknown FDT token {tok:#x} at {p:#x}")
    return {
        "totalsize": totalsize,
        "default_config": default,
        "configs": configs,
        "fdt_md5": fdt,
        "kernel_len": len(kernel) if kernel is not None else None,
        "kernel_md5": md5(kernel) if kernel is not None else None,
    }


def inspect(path):
    data = Path(path).read_bytes()
    out = {
        "file": Path(path).name,
        "size": len(data),
        "md5": md5(data),
        "sha256": sha256(data),
        "container_magic": data[:4].hex(),
    }
    fit_off = data.find(b"\xd0\x0d\xfe\xed")
    if fit_off < 0:
        raise ValueError("kernel FIT magic d00dfeed not found")
    out["fit_offset"] = hex(fit_off)
    # u-boot is from 0x200 up to FIT; normally LZMA-Alone
    ub_comp = data[0x200:fit_off]
    try:
        ub = lzma.decompress(ub_comp, format=lzma.FORMAT_ALONE)
        out["uboot"] = {
            "compressed_len": len(ub_comp),
            "uncompressed_len": len(ub),
            "md5": md5(ub),
            "version": next(
                (x.decode(errors="replace") for x in ub.split(b"\0") if b"U-Boot 2016" in x), None
            ),
        }
    except Exception as exc:  # noqa: BLE001
        out["uboot"] = {"error": str(exc)}
    out["fit"] = parse_fit(data[fit_off:])
    rootfs_off = data.find(b"hsqs")
    if rootfs_off < 0:
        raise ValueError("rootfs SquashFS magic hsqs not found")
    sb = data[rootfs_off : rootfs_off + 128]
    out["rootfs"] = {
        "offset": hex(rootfs_off),
        "bytes_used": hex(struct.unpack_from("<Q", sb, 0x28)[0]),
        "inodes": struct.unpack_from("<I", sb, 4)[0],
        "compression_id": struct.unpack_from("<H", sb, 0x14)[0],
        "block_size": struct.unpack_from("<I", sb, 0x0C)[0],
        "mkfs_time": datetime.fromtimestamp(
            struct.unpack_from("<I", sb, 0x08)[0], tz=timezone.utc
        ).strftime("%Y-%m-%d %H:%M:%S UTC"),
    }
    out["extract"] = None
    return out, data, fit_off, rootfs_off


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("firmware")
    ap.add_argument("--extract", metavar="DIR", help="write u-boot LZMA, kernel FIT, rootfs SquashFS")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    info, data, fit_off, rootfs_off = inspect(args.firmware)
    if args.extract:
        d = Path(args.extract)
        d.mkdir(parents=True, exist_ok=True)
        (d / "u-boot.lzma").write_bytes(data[0x200:fit_off])
        (d / "kernel.fit").write_bytes(data[fit_off:rootfs_off])
        (d / "rootfs.squashfs").write_bytes(data[rootfs_off:])
        info["extract"] = str(d)
    if args.json:
        print(json.dumps(info, ensure_ascii=False, indent=2))
    else:
        print(f"file: {info['file']}  size: {info['size']}  md5: {info['md5']}  sha256: {info['sha256']}")
        ub = info.get("uboot", {})
        if "error" in ub:
            print(f"  u-boot: error {ub['error']}")
        else:
            print(f"  u-boot: LZMA {ub['compressed_len']} -> {ub['uncompressed_len']} B, md5 {ub['md5']}")
            print(f"          {ub['version']}")
        fit = info["fit"]
        print(f"  FIT: totalsize={fit['totalsize']:#x}, default={fit['default_config']}, configs={list(fit['configs'])}")
        print(f"       kernel@1 len={fit['kernel_len']} md5={fit['kernel_md5']}")
        for node, h in sorted(fit["fdt_md5"].items()):
            print(f"       {node}: md5={h}")
        rs = info["rootfs"]
        print(f"  rootfs @{rs['offset']}: bytes_used={rs['bytes_used']}, inodes={rs['inodes']}, "
              f"compression={rs['compression_id']}, mkfs={rs['mkfs_time']}")
        if info["extract"]:
            print(f"  extracted to {info['extract']}/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
