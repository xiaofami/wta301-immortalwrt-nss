#!/usr/bin/env bash
# Read-only sanity checks for a built WTA301 + NSS image.
# Usage: bash scripts/verify-image.sh <built-sysupgrade-or-initramfs.itb> [rootfs-dir]
set -uo pipefail

IMG=${1:?usage: verify-image.sh <image> [rootfs-dir]}
ROOTFS=${2:-}
FAIL=0

check() {
    if eval "$2"; then
        printf '  [PASS] %s\n' "$1"
    else
        printf '  [FAIL] %s\n' "$1"
        FAIL=1
    fi
}

has_magic() {
    [ -f "$1" ] && [ "$(od -An -tx1 -N4 "$1" | tr -d ' \n')" = "$2" ]
}

echo "== Image: $IMG =="
check "file exists and non-empty" '[ -s "$IMG" ]'
if [ -f "$IMG" ]; then
    echo "  size: $(stat -c %s "$IMG") bytes"
    echo "  md5 : $(md5sum "$IMG" | cut -d' ' -f1)"

    if has_magic "$IMG" d00dfeed; then
        echo "  format: FIT image"
        check "FIT magic d00dfeed present" 'true'
        check "FIT has config@mp03.1" 'grep -aq "config@mp03.1" "$IMG"'
        check "FIT has config@mp02.1" 'grep -aq "config@mp02.1" "$IMG"'
    elif tar -tf "$IMG" >/dev/null 2>&1; then
        echo "  format: sysupgrade tar"
        check "sysupgrade tar is readable" 'true'
        check "sysupgrade contains kernel" 'tar -tf "$IMG" | grep -qE "(^|/)kernel$"'
        check "sysupgrade contains rootfs" 'tar -tf "$IMG" | grep -qE "(^|/)root$"'
        check "sysupgrade contains CONTROL" 'tar -tf "$IMG" | grep -qE "(^|/)CONTROL$"'
        tmp=$(mktemp -d)
        tar -xf "$IMG" -C "$tmp" 2>/dev/null
        k=$(find "$tmp" -type f -name kernel | head -1)
        r=$(find "$tmp" -type f -name root | head -1)
        check "kernel is FIT (d00dfeed)" 'has_magic "$k" d00dfeed'
        check "root is squashfs (hsqs)" 'has_magic "$r" 68737173'
        check "kernel fits 0x740000 partition" '[ -n "$k" ] && [ "$(stat -c %s "$k")" -le 7602176 ]'
        check "rootfs fits 0xc00000 partition" '[ -n "$r" ] && [ "$(stat -c %s "$r")" -le 12582912 ]'
        check "FIT has config@mp03.1" 'grep -aq "config@mp03.1" "$k"'
        check "FIT has config@mp02.1" 'grep -aq "config@mp02.1" "$k"'
        rm -rf "$tmp"
    else
        echo "  format: unknown"
        check "FIT magic d00dfeed present" 'false'
    fi
fi

if [ -n "${ROOTFS:-}" ] && [ -d "$ROOTFS" ]; then
    echo "== Rootfs: $ROOTFS =="
    check "qca-nss-drv.ko present" 'find "$ROOTFS" -name "qca-nss-drv.ko" | grep -q .'
    check "qca-dwmac-nss.ko present" 'find "$ROOTFS" -name "qca-dwmac-nss.ko" | grep -q .'
    check "ecm.ko present" 'find "$ROOTFS" -name "ecm.ko" | grep -q .'
    check "qca-nss0-retail.bin present" 'find "$ROOTFS" -name "qca-nss0-retail.bin" | grep -q .'
    check "IPQ5018 board-2.bin present" '[ -s "$ROOTFS/lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin" ]'
    check "QCN6122 board-2.bin present" '[ -s "$ROOTFS/lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin" ]'
    check "nss init script present" 'find "$ROOTFS" -path "*init.d*nss*" | grep -q .'
fi

if [ "$FAIL" -ne 0 ]; then
    echo "RESULT: FAIL — do not flash"
    exit 1
fi
echo "RESULT: PASS (static checks only; hardware test still required)"
