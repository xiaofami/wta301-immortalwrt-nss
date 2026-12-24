# 6.18 → 6.12 NSS 回移技术基线

## 基线锁定

| 组件 | 版本 / 分支 | 作用 |
|---|---|---|
| `immortalwrt/immortalwrt` | tag `v25.12.2`（2026-09-06，Linux 6.12） | 官方最新稳定版，提供 `qualcommax/ipq50xx` 与 LuCI |
| `kuncy7/openwrt-nss-edma` | `c3po-tag-8021q` | IPQ5018 NSS 内核补丁 + `qca-dwmac-nss` / `qca-dsa-nss` / `rtl8367s-nss` / `nss-tools` |
| `kuncy7/nss-packages` | `ipq50xx-rebase` | `qca-nss-drv` / `ecm` / `clients` / `nss-firmware` / `sqm-scripts-nss` |
| `HeRockOne/TP-Link-WTA301-OpenWrt` | `master` | WTA301 6.12 板级：DTS、分区、caldata、overlay、MAC、`.config` |

## 为什么必须「回移」而不是直接套

1. `v25.12.2` 的 `qualcommax` 是 6.12，且**不含任何 NSS 支持**（`patches-6.12` 里只有 `0135-arm64-dts-qcom-ipq6018-add-NSS-reserved-memory.patch`）。
2. `kuncy7` 的 IPQ5018 NSS 路线基于 6.18，核心是给上游 `stmmac` 加一个 data-plane claim API（`0956`），让 `kmod-qca-dwmac-nss` 接管 GMAC 数据面，而不替换成 `qca-nss-dp` + `qca-ssdk`。
3. 6.12 与 6.18 的 `stmmac` / `net/dsa` 结构差异较大，**`0954`、`0956`..`0958e` 必然需要逐 hunk 适配**；`scripts/backport-nss.sh` 只做机械拷贝与 `patch --dry-run`，冲突需人工解决。

## 回移后的板级差异（相对 HeRockOne 纯 CPU 版）

| 编号 | 改动 | 依据 |
|---|---|---|
| N1 | `#include "ipq5018-nss.dtsi"` | kuncy7 树里该文件声明 `nss@40000000` / `qcom,nss` / `nss-common`，无此节点 `qca-nss-drv` 不 probe |
| N2 | `nss_region` = 8 MiB @0x40000000 | 原厂 1.0.12 保留 8 MiB；256 MiB 板用 16 MiB 会挤占 ath11k |
| N3 | `&wifi { nss-radio-priority = <0>; }` | 单核 UBI32 上 2.4G 射频线程优先级需低于以太网出口线程 |

其他保持 HeRockOne 6.12 已验证值：`nand-ecc-strength = 8 / step-size 512`、SGMII 1G、`qcom,ath11k-fw-memory-mode = <2>`、`coherent_pool=2M`、`kernel@4880000` 长度 `0x740000`。

## 验证状态（诚实标注，随 CI 更新）

| 项目 | 状态 |
|---|---|
| 板级 DTS / 分区 / MAC / caldata / BDF | ✅ 基于真机已验证工程，BDF 从用户 r1 ART 重新生成并校验容器 |
| 6.12 基座补丁 `0920-0926`（uniphy/dwmac/realtek DSA） | ✅ CI 上全部成功应用（R2-R5 连续四轮通过） |
| feeds 注册（LuCI/packages + kuncy7 nss feed） | ✅ `feeds update -a` 修复后，`qca-nss-drv`/`ecm`/`clients`/`firmware`/`userspace`/`sqm` 全部注册 |
| NSS 内核补丁 `0956` `0957` `0958` `0958a-dwmac1000` `0958a-refuse` `0958b` | ✅ CI 上真实应用成功 |
| `0958c`（dp_link_lock 序列化） | 🟡 6.12 拆分修正版已入库，本地模拟 7/7 hunk 通过，待 CI 验证 |
| `0958d`（netdev stats）`0958e`（RX buffers） | 🟨 `0958e` 模拟 OK；`0958d` 待验证 |
| `0959a/b`（tag_8021q）`096x`（ECM/clients） | ❌ 模拟 CONFLICT，待逐个 rebase |
| `kuncy7/nss-packages` 在 6.12 上编译 | ❌ **未验证**（feed 面向 6.18 开发，`0000-treewide-build-only-for-Linux-6.18-and-7.3.patch` 需重写） |
| `rtl8365mb-8021q` tagger 在 v25.12.2 是否存在 | ❌ **未验证** |
| `GCC_UBI0_*_CLK` 时钟符号是否存在于 6.12 gcc-ipq5018.h | ❌ **未验证** |
| 真机启动 / NSS ECM 卸载 / Wi-Fi 卸载 | ❌ **未验证** |

## 首轮构建排障顺序

1. `bash scripts/prepare.sh` → 看 `BACKPORT-REPORT.md` 的冲突表。
2. 若 `KSRC` 为 NOT FOUND，先 `cd build/immortalwrt && make target/linux/prepare`，再重跑 `backport-nss.sh` 让 dry-run 真正跑起来。
3. 逐条修 `0954` / `0956`..`0958e` 冲突；修完后确认 `make target/linux/prepare` 不再报 patch 失败。
4. `make defconfig` 后**逐个复查** `CONFIG_PACKAGE_kmod-qca-dwmac-nss`、`CONFIG_PACKAGE_kmod-qca-nss-drv`、`CONFIG_PACKAGE_kmod-qca-nss-ecm`、`CONFIG_NSS_MEM_PROFILE_LOW` 是否为 `=y`（defconfig 静默丢配置是真实踩过的坑）。
5. 出包后跑 `scripts/verify-image.sh`；再上真机（插网线、TTL 在手）验证 `dmesg | grep -i nss`、`cat /sys/kernel/debug/qca-nss-drv/stats/ipv4`。
