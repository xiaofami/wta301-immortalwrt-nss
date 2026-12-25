#!/usr/bin/env bash
# Prepare an ImmortalWrt v25.12.2 (Linux 6.12) tree for TP-Link WTA301 + NSS.
# Idempotent: re-running does not duplicate appended blocks.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${BUILD:-"$ROOT/build"}
TREE=${TREE:-"$BUILD/immortalwrt"}
KUNCY=${KUNCY:-"$BUILD/kuncy7"}
HERO=${HERO:-"$BUILD/hero"}
QCOM=$TREE/target/linux/qualcommax
DTS=$QCOM/files/arch/arm64/boot/dts/qcom

log() { printf '\n=== %s ===\n' "$*"; }

log "1/10 checkout baselines"
[ -f "$TREE/Makefile" ] || git clone --depth 1 --branch v25.12.2 \
    https://github.com/immortalwrt/immortalwrt.git "$TREE"
[ -f "$KUNCY/README.md" ] || git clone --depth 1 --branch c3po-tag-8021q \
    https://github.com/kuncy7/openwrt-nss-edma.git "$KUNCY"
[ -f "$HERO/README.md" ] || git clone --depth 1 \
    https://github.com/HeRockOne/TP-Link-WTA301-OpenWrt.git "$HERO" || true

log "2/10 feeds (ImmortalWrt + kuncy7 IPQ5018 NSS feed)"
cp -f "$ROOT/feeds.conf.default" "$TREE/feeds.conf.default"

# Optional: China mirror for the dl/ source-package directory. Local builds on
# a slow uplink should export DL_MIRROR_CN=1; GitHub Actions runners leave it
# unset (they pull from upstream at LAN speed).
if [ "${DL_MIRROR_CN:-0}" = "1" ]; then
    sed -i 's|https://sources.openwrt.org|https://mirror.nju.edu.cn/openwrt/sources https://mirrors.ustc.edu.cn/openwrt/sources|g' \
        "$TREE/include/download.mk" 2>/dev/null || true
    echo "dl mirror: CN (nju/ustc openwrt sources)"
fi


log "2b/10 local build-system patches (FIT multi-config)"
for p in "$ROOT"/patches/build/*.patch; do
    [ -f "$p" ] || continue
    if (cd "$TREE" && git apply --reverse --check "$p") >/dev/null 2>&1; then
        echo "build-patch: already applied $(basename "$p")"
    else
        (cd "$TREE" && git apply "$p")
        echo "build-patch: applied $(basename "$p")"
    fi
done

log "3/10 board 6.12 drivers, patches, config-default"
# kuncy7 files overlay first (nf_conntrack_dscpremark_ext.c/.h, 6.18 pcs-qca-uniphy, ...)
[ -d "$KUNCY/target/linux/qualcommax/files" ] && \
    cp -a "$KUNCY/target/linux/qualcommax/files/." "$QCOM/files/"
# ...then our 6.12-adapted board drivers take precedence
# (dwmac-ipq5018, 6.12-fixed pcs-qca-uniphy, realtek DSA split, WTA301 DTS)
cp -a "$ROOT/files/." "$QCOM/files/"

# Keep ImmortalWrt 6.12 target DTS files: kuncy7 6.18 tree overwrites
# ipq5018-ess.dtsi etc. with versions missing required includes
# (dt-bindings/net/qcom-ipq-ess.h), leaving MAC_MODE_* undefined.
if git -C "$TREE" rev-parse --git-dir >/dev/null 2>&1; then
    git -C "$TREE" checkout -- target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/
fi

# fwnode-PCS framework + phylink enhancements (737-01..07, 704, 650-653/702):
# provides linux/pcs/pcs-provider.h and the phylink hooks the 6.18-era
# pcs-qca-uniphy driver needs; taken from OpenWrt v25.12.6 where the same
# combination is build-proven on 6.12. ImmortalWrt v25.12.2 lacks these.
mkdir -p "$TREE/target/linux/generic/pending-6.12" "$TREE/target/linux/generic/backport-6.12"
for p in "$ROOT"/patches/generic-pending-6.12/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$TREE/target/linux/generic/pending-6.12/"
done
for p in "$ROOT"/patches/generic-backport-6.12/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$TREE/target/linux/generic/backport-6.12/"
done

# 6.12 base patches (0920-0926, WTA301 mainline DWMAC + UNIPHY PCS)
mkdir -p "$QCOM/patches-6.12"
for p in "$ROOT"/patches/kernel-6.12/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$QCOM/patches-6.12/"
done

# ath11k 256M ring-size patch
mkdir -p "$TREE/package/kernel/mac80211/patches/ath11k"
for p in "$ROOT"/patches/mac80211/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$TREE/package/kernel/mac80211/patches/ath11k/"
done

# ipq50xx kernel config-default additions (idempotent)
if ! grep -q 'CONFIG_DWMAC_IPQ5018' "$QCOM/ipq50xx/config-default"; then
    printf '\n' >> "$QCOM/ipq50xx/config-default"
    cat "$ROOT/board/ipq50xx-config-default.append" >> "$QCOM/ipq50xx/config-default"
fi

log "4/10 image/ipq50xx.mk Device/tplink_wta301"
if ! grep -q 'Device/tplink_wta301' "$QCOM/image/ipq50xx.mk"; then
    printf '\n' >> "$QCOM/image/ipq50xx.mk"
    cat "$ROOT/board/ipq50xx-device.mk" >> "$QCOM/image/ipq50xx.mk"
fi

log "4b/10 netfilter package deps for NSS DSCPREMARK"
python3 - "$TREE/package/kernel/linux/modules/netfilter.mk" <<'PYNET'
import sys
p=sys.argv[1]; s=open(p).read()
old="define KernelPackage/ipt-ipopt\n  TITLE:=Modules for matching/changing IP packet options\n  KCONFIG:=$(KCONFIG_IPT_IPOPT)\n  FILES:=$(foreach mod,$(IPT_IPOPT-m),$(LINUX_DIR)/net/$(mod).ko)\n  AUTOLOAD:=$(call AutoProbe,$(notdir $(IPT_IPOPT-m)))\n  $(call AddDepends/ipt)"
if old in s:
    new=old.replace("  $(call AddDepends/ipt)", "  $(call AddDepends/ipt,+kmod-nf-conntrack)")
    open(p,"w").write(s.replace(old,new,1))
    print("patched ipt-ipopt deps: +kmod-nf-conntrack")
PYNET

# fstools: make mount_root done()/factoryreset honor fstools_overlay_name
# (without this the custom UBI volume wta301data never gets FS_STATE_READY
# and the overlay is wiped on every boot; factoryreset also fails).
mkdir -p "$TREE/package/system/fstools/patches"
for p in "$ROOT"/patches/fstools/*.patch; do
    [ -f "$p" ] && cp -f "$p" "$TREE/package/system/fstools/patches/"
done

log "5/10 base-files (MAC / caldata / sysupgrade / BDF)"
BASE=$QCOM/ipq50xx/base-files
mkdir -p "$BASE/etc/board.d" "$BASE/etc/hotplug.d/firmware" "$BASE/lib/upgrade" \
         "$BASE/lib/firmware/ath11k/IPQ5018/hw1.0" \
         "$BASE/lib/firmware/ath11k/QCN6122/hw1.0"
cp -f "$ROOT/board/base-files/etc/board.d/90_wta301" "$BASE/etc/board.d/"
cp -f "$ROOT/board/base-files/etc/hotplug.d/firmware/12-wta301-caldata" "$BASE/etc/hotplug.d/firmware/"
cp -f "$ROOT/board/platform.sh" "$BASE/lib/upgrade/platform.sh"
cp -f "$ROOT/board/bdf/board2-wta301-ipq5018-2g.bin" \
      "$BASE/lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin"
cp -f "$ROOT/board/bdf/board2-wta301-qcn6122-5g.bin" \
      "$BASE/lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin"

log "6/10 config seed"
cp -f "$ROOT/config/hero-2512.config" "$TREE/.config"
cat "$ROOT/config/fragment.nss" >> "$TREE/.config"

log "7/10 feeds update + install"
(cd "$TREE" && ./scripts/feeds update -a && ./scripts/feeds install -a)

log "8/10 prepare 6.12 kernel source and place NSS DTS"
(cd "$TREE" && make target/linux/prepare) || true

# NSS DTS include comes from the kuncy7 6.18 tree
mkdir -p "$DTS"
cp -f "$KUNCY/target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq5018-nss.dtsi" "$DTS/"
cp -f "$ROOT/board/ipq5018-gmac.dtsi" "$DTS/"
cp -f "$ROOT/board/ipq5018-wta301.dts" "$DTS/"

# N2: choose the nss_region overlay based on the actual 6.12 ipq5018.dtsi
KIPQ=$(find "$TREE/build_dir" -type f -path '*arch/arm64/boot/dts/qcom/ipq5018.dtsi' 2>/dev/null | head -n 1 || true)
echo "6.12 ipq5018.dtsi: ${KIPQ:-NOT FOUND}"
if [ -n "$KIPQ" ] && grep -q 'nss_region:' "$KIPQ"; then
    OVERLAY="$ROOT/board/nss-region-with-label.dtsi"
else
    OVERLAY="$ROOT/board/nss-region-no-label.dtsi"
fi
echo "nss_region overlay: $OVERLAY"
printf '\n/* appended by prepare.sh: 8 MiB NSS carveout for 256 MiB board */\n' >> "$DTS/ipq5018-wta301.dts"
cat "$OVERLAY" >> "$DTS/ipq5018-wta301.dts"

log "9/10 backport NSS 6.18 -> 6.12 patch set"
bash "$ROOT/scripts/backport-nss.sh" "$TREE" "$KUNCY" | tee "$ROOT/BACKPORT-REPORT.md"

log "9b/10 apply NSS feed 6.12 compatibility patches"
if [ -d "$ROOT/patches/nss-6.12" ]; then
    for pkgdir in "$ROOT"/patches/nss-6.12/*; do
        [ -d "$pkgdir" ] || continue
        pkg=$(basename "$pkgdir")
        if [ -d "$TREE/feeds/nss/$pkg/patches" ]; then
            cp -f "$pkgdir"/*.patch "$TREE/feeds/nss/$pkg/patches/"
            echo "nss-6.12: patched $pkg"
        else
            echo "nss-6.12: WARN feed package $pkg not found" >&2
        fi
    done
fi

log "10/10 defconfig + readiness"
# Re-seed .config here: step 8 (make target/linux/prepare) runs the build
# system before the NSS kernel packages exist, which can rewrite .config and
# silently drop every CONFIG_PACKAGE_* NSS symbol.  Re-applying the full seed
# after step 9 guarantees the NSS options survive `make defconfig`.
cp -f "$ROOT/config/hero-2512.config" "$TREE/.config"
printf "\n" >> "$TREE/.config"
cat "$ROOT/config/fragment.nss" >> "$TREE/.config"
(cd "$TREE" && make defconfig)
{
    echo "# Build readiness"
    echo "- baseline: ImmortalWrt v25.12.2 / Linux 6.12"
    echo "- NSS feed: kuncy7/nss-packages;ipq50xx-rebase"
    echo "- BDF md5:"
    md5sum "$ROOT"/board/bdf/*.bin
    echo "- key NSS symbols in .config:"
    grep -E 'CONFIG_(PACKAGE_kmod-qca-|NSS_|PACKAGE_nss-|PACKAGE_sqm-scripts-nss|PCS_QCA_UNIPHY|DWMAC_IPQ5018)' "$TREE/.config" || true
} > "$ROOT/BUILD-READINESS.md"

echo "Prepared: $TREE"
echo "Next: cd $TREE && make -j$(nproc)"
