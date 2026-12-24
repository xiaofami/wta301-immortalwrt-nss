#!/usr/bin/env bash
# Prepare an ImmortalWrt v25.12.2 (Linux 6.12) tree for TP-Link WTA301 + NSS.
# Idempotent: re-running does not duplicate appended blocks.
#
# Usage:
#   bash scripts/prepare.sh                       # checkout under ./build
#   TREE=/path/to/immortalwrt bash scripts/prepare.sh
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${BUILD:-"$ROOT/build"}
TREE=${TREE:-"$BUILD/immortalwrt"}
KUNCY=${KUNCY:-"$BUILD/kuncy7"}
HERO=${HERO:-"$BUILD/hero"}
DTS=$TREE/target/linux/qualcommax/files/arch/arm64/boot/dts/qcom

log() { printf '\n=== %s ===\n' "$*"; }

log "1/9 checkout baselines"
[ -f "$TREE/Makefile" ] || git clone --depth 1 --branch v25.12.2 \
    https://github.com/immortalwrt/immortalwrt.git "$TREE"
[ -f "$KUNCY/README.md" ] || git clone --depth 1 --branch c3po-tag-8021q \
    https://github.com/kuncy7/openwrt-nss-edma.git "$KUNCY"
# Optional reference tree for WTA301 6.12 board files (already vendored here).
[ -f "$HERO/README.md" ] || git clone --depth 1 \
    https://github.com/HeRockOne/TP-Link-WTA301-OpenWrt.git "$HERO" || true

log "2/9 feeds (ImmortalWrt + kuncy7 IPQ5018 NSS feed)"
cp -f "$ROOT/feeds.conf.default" "$TREE/feeds.conf.default"

log "3/9 board DTS + ipq5018-nss.dtsi"
mkdir -p "$DTS"
cp -f "$ROOT/board/ipq5018-wta301.dts" "$DTS/"
cp -f "$ROOT/board/ipq5018-gmac.dtsi" "$DTS/"
cp -f "$KUNCY/target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-nss.dtsi" "$DTS/"

# N2: choose the nss_region overlay based on whether 6.12's ipq5018.dtsi
# already declares the label. Look in both OpenWrt's DTS dir and the prepared
# kernel source; default to the no-label variant and flag it for review.
if grep -R -q 'nss_region:' "$TREE/target/linux/qualcommax/files" \
      "$TREE/build_dir" 2>/dev/null; then
    OVERLAY="$ROOT/board/nss-region-with-label.dtsi"
    echo "ipq5018.dtsi has nss_region label -> with-label overlay"
else
    OVERLAY="$ROOT/board/nss-region-no-label.dtsi"
    echo "nss_region label not found -> no-label overlay (verify after first kernel prepare)"
fi
if ! grep -q 'nss_region' "$DTS/ipq5018-wta301.dts"; then
    printf '\n/* appended by prepare.sh: 8 MiB NSS carveout for 256 MiB board */\n' >> "$DTS/ipq5018-wta301.dts"
    cat "$OVERLAY" >> "$DTS/ipq5018-wta301.dts"
fi

log "4/9 image/ipq50xx.mk Device/tplink_wta301"
if ! grep -q 'Device/tplink_wta301' "$TREE/target/linux/qualcommax/image/ipq50xx.mk"; then
    printf '\n' >> "$TREE/target/linux/qualcommax/image/ipq50xx.mk"
    cat "$ROOT/board/ipq50xx-device.mk" >> "$TREE/target/linux/qualcommax/image/ipq50xx.mk"
fi

log "5/9 base-files (MAC / caldata / sysupgrade / BDF)"
BASE=$TREE/target/linux/qualcommax/ipq50xx/base-files
mkdir -p "$BASE/etc/board.d" "$BASE/etc/hotplug.d/firmware" \
         "$BASE/lib/upgrade" \
         "$BASE/lib/firmware/ath11k/IPQ5018/hw1.0" \
         "$BASE/lib/firmware/ath11k/QCN6122/hw1.0"
cp -f "$ROOT/board/base-files/etc/board.d/90_wta301" "$BASE/etc/board.d/"
cp -f "$ROOT/board/base-files/etc/hotplug.d/firmware/12-wta301-caldata" "$BASE/etc/hotplug.d/firmware/"
cp -f "$ROOT/board/platform.sh" "$BASE/lib/upgrade/platform.sh"
cp -f "$ROOT/board/bdf/board2-wta301-ipq5018-2g.bin" \
      "$BASE/lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin"
cp -f "$ROOT/board/bdf/board2-wta301-qcn6122-5g.bin" \
      "$BASE/lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin"

log "6/9 board-specific patches (6.12 kernel + fstools)"
for p in "$ROOT"/patches/kernel-6.12/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$TREE/target/linux/qualcommax/patches-6.12/"
done
for p in "$ROOT"/patches/fstools/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$TREE/package/system/fstools/patches/"
done

log "7/9 backport NSS 6.18 -> 6.12 patch set"
bash "$ROOT/scripts/backport-nss.sh" "$TREE" "$KUNCY" | tee "$ROOT/BACKPORT-REPORT.md"

log "8/9 feeds update + config"
(cd "$TREE" && ./scripts/feeds update -i && ./scripts/feeds install -a)
cp -f "$ROOT/config/hero-2512.config" "$TREE/.config"
cat "$ROOT/config/fragment.nss" >> "$TREE/.config"
(cd "$TREE" && make defconfig)

log "9/9 readiness summary"
{
    echo "# Build readiness"
    echo "- baseline: ImmortalWrt v25.12.2 / Linux 6.12"
    echo "- target: tplink_wta301 (ipq50xx)"
    echo "- nss feed: kuncy7/nss-packages;ipq50xx-rebase"
    echo "- BDF: from r1 ART, md5:"
    md5sum "$ROOT"/board/bdf/*.bin
    echo "- NSS symbols in .config:"
    grep -E 'CONFIG_(PACKAGE_kmod-qca-|NSS_|PACKAGE_nss-|PACKAGE_sqm-scripts-nss)' "$TREE/.config" || true
} > "$ROOT/BUILD-READINESS.md"

echo "Prepared: $TREE"
echo "Next: cd $TREE && make -j$(nproc)"
echo "WARNING: 6.12 NSS backport is NOT build-verified; see BACKPORT-REPORT.md"
