#!/usr/bin/env bash
# Extract the IPQ5018 NSS backport set from kuncy7/openwrt-nss-edma (6.18)
# into an ImmortalWrt v25.12.2 (6.12) tree, and report patch applicability.
#
# This script is HONEST about what it can and cannot do:
#   - it copies the driver packages and the exact 6.18 patch filenames;
#   - it runs `patch --dry-run` against the prepared 6.12 kernel source when
#     available, and marks each patch OK / CONFLICT / NOT-CHECKED;
#   - it NEVER claims the 6.12 backport is build- or boot-verified.
set -uo pipefail

TREE=${1:?usage: backport-nss.sh <immortalwrt-tree> <kuncy7-tree>}
KUNCY=${2:?usage: backport-nss.sh <immortalwrt-tree> <kuncy7-tree>}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KPATCH=$KUNCY/target/linux/qualcommax/patches-6.18
TPATCH=$TREE/target/linux/qualcommax/patches-6.12
REPORT=${REPORT:-BACKPORT-REPORT.md}

# WTA301 is IPQ5018 + RTL8367S (dsa topology with rtl8365mb-8021q tagger).
# These are the exact filenames in c3po-tag-8021q relevant to that path.
# Base 6.12 patches (0723/0842/0951/0954 equivalents: 0920-0926) are vendored
# in patches/kernel-6.12/ and do not need the 6.18 backport list.
# Only the NSS-specific 6.18 patches remain below.
PATCHES=(
  0956-net-stmmac-add-a-data-plane-claim-API-for-the-NSS-firmware.patch
  0957-net-stmmac-expose-DMA-status-and-an-RX-poll-kick-for-the-NSS-owner.patch
  0958-net-stmmac-let-the-NSS-owner-restore-the-firmware-descriptor-rings.patch
  0958a-net-stmmac-dwmac1000-keep-PAUSE-frames-out-of-the-receive-path.patch
  0958a-net-stmmac-refuse-ring-and-channel-changes-on-a-claimed-GMAC.patch
  0958b-net-stmmac-drop-host-TX-in-flight-when-the-NSS-firmware-claims-the-GMAC.patch
  0958c-net-stmmac-serialize-the-NSS-owner-link-callbacks-with-claim-and-release.patch
  0958d-net-stmmac-report-the-NSS-firmware-traffic-in-the-netdev-stats.patch
  0958e-net-stmmac-release-the-host-RX-buffers-of-a-claimed-GMAC.patch
  0959a-net-dsa-tag-8021q-unwind-failed-programming.patch
  0959b-net-dsa-retain-vlan-upper-filtering-for-vlan-taggers.patch
  0960-qca-nss-ecm-support-CORE.patch
  0961-qca-nss-ecm-support-PPPOE-offload.patch
  0963-qca-nss-ecm-support-netfilter-DSCPREMARK.patch
  0966-qca-nss-ecm-bridge-Fixes-for-Bridge-VLAN-Filtering.patch
  0966a-net-bridge-read-the-ECM-helpers-state-under-RCU.patch
  0969-qca-nss-clients-add-qdisc-support.patch
)

PACKAGES=(
  package/kernel/qca-dwmac-nss
  package/kernel/qca-dsa-nss
  package/kernel/rtl8367s-nss
  package/nss/nss-tools
)

# Locate a prepared 6.12 kernel tree if one exists
KSRC=$(find "$TREE/build_dir" -maxdepth 4 -type d -name 'linux-6.12.*' 2>/dev/null | head -n 1 || true)

out() { printf '%s\n' "$*"; }
out "# NSS 6.18 -> 6.12 backport report"
out ""
out "- Baseline: ImmortalWrt v25.12.2 (Linux 6.12)"
out "- Source: kuncy7/openwrt-nss-edma @ c3po-tag-8021q (validated on Linux 6.18)"
out "- Prepared kernel source for dry-run: ${KSRC:-NOT FOUND (run make target/linux/prepare first)}"
out ""

# --- Sequential simulation: replay the NSS patch series on a copy of the real
# prepared 6.12 kernel tree, so every CONFLICT shows up in one CI round
# instead of being discovered one per build. ---
SIM=""
SIMRESULT="none"
if [ -n "${KSRC:-}" ]; then
    SIM=$(mktemp -d /tmp/nss-sim.XXXXXX)
    # KSRC has already had ALL 6.12 patches applied by make target/linux/prepare,
    # including our 0920-0926 base. The simulation therefore only replays the
    # NSS series on top of that state.
    touchlist=$(cat "$ROOT"/patches/kernel-6.12/09[5-9]*.patch 2>/dev/null \
        | grep '^--- a/' | sed 's|^--- a/||' | sort -u)
    while IFS= read -r f; do
        [ -f "$KSRC/$f" ] || continue
        mkdir -p "$SIM/$(dirname "$f")"
        cp "$KSRC/$f" "$SIM/$f"
    done <<< "$touchlist"
fi

out "> ⚠️ **This is a mechanical extraction + dry-run report, NOT a build or boot verification.**
> Any row marked CONFLICT or NOT-CHECKED requires manual 6.12 adaptation before
> the image can compile. Do not flash an image until a clean build succeeds."
out ""
if [ -n "$SIM" ]; then
    out "> Sequential simulation tree: $SIM (base 0920-0926 replayed, then each NSS patch applied in order; a CONFLICT does not block later rows but they may depend on it)."
fi
out ""
out "## Kernel patches"
out ""
out "| Patch | Action | Sequential sim on 6.12 |"
out "|---|---|---|"

for p in "${PATCHES[@]}"; do
    src="$KPATCH/$p"
    localp="$ROOT/patches/kernel-6.12/$p"
    dst="$TPATCH/$p"
    if [ -f "$localp" ]; then
        # 6.12-adapted patch vendored in this repo wins over the 6.18 original
        cp -f "$localp" "$dst"
        status="local 6.12 adaptation"
    elif [ ! -f "$src" ]; then
        out "| \`$p\` | MISSING IN UPSTREAM 6.18 TREE | - |"
        continue
    elif [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        status="already present"
    else
        cp -f "$src" "$dst"
        status="copied (6.18 original)"
    fi
    if [ -n "$SIM" ]; then
        if (cd "$SIM" && patch -p1 -F 3 --silent --dry-run < "$dst") >/dev/null 2>&1; then
            dry="OK"
            (cd "$SIM" && patch -p1 -F 3 --silent < "$dst") >/dev/null 2>&1 || true
        else
            dry="**CONFLICT** (needs 6.12 rebase)"
        fi
    else
        dry="NOT-CHECKED"
    fi
    out "| \`$p\` | $status | $dry |"
done

out ""
out "## Kernel packages"
out ""
for pkg in "${PACKAGES[@]}"; do
    if [ -d "$KUNCY/$pkg" ]; then
        mkdir -p "$TREE/$(dirname "$pkg")"
        cp -a "$KUNCY/$pkg" "$TREE/$pkg"
        out "| \`$pkg\` | copied |"
    else
        out "| \`$pkg\` | MISSING IN UPSTREAM 6.18 TREE |"
    fi
done

out ""
out "## Known 6.18 -> 6.12 adaptation risks"
out ""
cat <<'EOF'
1. `0954` / `0956`..`0958e` touch `drivers/net/ethernet/stmicro/stmmac/`; 6.12
   has a different stmmac structure than 6.18 — expect the bulk of conflicts here.
2. `tag_8021q` for RTL8367S relies on `rtl8365mb-8021q`. Verify that
   v25.12.2's `target/linux/generic` already carries the Realtek tag_8021q
   tagger; if not, backport it from 6.18 generic patches as well.
3. `ipq5018-nss.dtsi` references `GCC_UBI0_*_CLK` symbols — check
   `include/dt-bindings/clock/qcom,gcc-ipq5018.h` in the 6.12 kernel.
4. `qca-nss-drv` / `qca-nss-ecm` from `kuncy7/nss-packages;ipq50xx-rebase`
   carry their own kernel-version compatibility patch queue; verify they apply
   on 6.12 (the feed is developed against 6.18).
5. Memory budget: WTA301 has 256 MiB RAM with only ~40 MiB free at idle.
   Keep `CONFIG_NSS_MEM_PROFILE_LOW=y` and the 8 MiB `nss_region`.
EOF
