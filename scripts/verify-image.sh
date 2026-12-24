#!/usr/bin/env bash
# Read-only sanity checks for a built WTA301 + NSS image.
# Usage: bash scripts/verify-image.sh <built-sysupgrade-or-factory-bin> [rootfs-dir]
set -uo pipefail

IMG=${1:?usage: verify-image.sh <image.bin> [rootfs-dir]}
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

echo "== Image: $IMG =="
check "file exists and non-empty" '[ -s "$IMG" ]'
if [ -f "$IMG" ]; then
    echo "  size: $(stat -c %s "$IMG") bytes"
    echo "  md5 : $(md5sum "$IMG" | cut -d' ' -f1)"
    check "FIT magic d00dfeed present" '[ "$(od -An -tx1 -N4 "$IMG" | tr -d " \n")" = "d00dfeed" ]'
fi

if [ -n "${ROOTFS:-}" ] && [ -d "$ROOTFS" ]; then
    echo "== Rootfs: $ROOTFS =="
    check "qca-nss-drv.ko present" 'find "$ROOTFS" -name "qca-nss-drv.ko" | grep -q .'
    check "qca-dwmac-nss.ko present" 'find "$ROOTFS" -name "qca-dwmac-nss.ko" | grep -q .'
    check "qca-nss-ecm.ko present" 'find "$ROOTFS" -name "qca-nss-ecm.ko" | grep -q .'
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
