# WTA301 · ImmortalWrt v25.12.2 + IPQ5018 NSS（6.12 回移）

> **目标**：为 TP-Link WTA301（IPQ5018 + QCN6122 + RTL8367S，256 MiB RAM / 128 MiB NAND）
> 构建基于 **ImmortalWrt 官方最新稳定版 `v25.12.2`（Linux 6.12）**、且能驱动 **Qualcomm NSS 硬件卸载**的固件工程。
>
> ✅ **当前状态（2026-12-25，build12，按三台 scv1 实机调查修正 + fstools overlay 修复）：本地全量编译通过（`make -j6 V=s` rc=0），**
> 产出 sysupgrade 16,077,083 B（sha256 `c2fba803…`，rootfs 11,764,736 B，装在 12 MiB 分区内，余量 818,176 B）和 initramfs，静态校验 PASS；`mount_root`/`factoryreset` 的 `fstools_overlay_name` 补丁已生效，overlay 可用约 27.9 MiB。
> 本版已适配 scv1 GPIO（UART gpio20/21、按键 31/32、LED 19、开关/PHY 复位 29/39）、FIT 同时带
> `config@mp03.1`（默认）与 `config@mp02.1`，并移除无 USB/定频 CPU 的无用包（252→224 包）。
> 细节、镜像 SHA-256 和已知缺口见 **`BUILD-READINESS.md`**，迭代修复记录见 **`BUILD-LOG.md`**，
> 槽位/刷机流程见 **`FLASH-GUIDE.md`**（先 r1 + TTL/kit 验证，master/r2 用各自 ART 的 BDF）。
> ⏳ 尚未上机：未刷入真机，未验证启动/NSS 实际卸载。**已知限制**：Wi-Fi offload 未编译
> （`CONFIG_NSS_DRV_WIFIOFFLOAD_ENABLE` 未开，6.12 ath11k 无 `nss_offload` 参数）；RTL8367S 的
> `tag_rtl8365mb_8021q` / family-D 补丁未回移到 6.12，DSA 交换口预计仍走主机路径。请先按 `BASELINE.md`
> 与 `FLASH-GUIDE.md` 完成真机验证再依赖。

## 为什么是「6.12 回移」

| 事实 | 后果 |
|---|---|
| ImmortalWrt `v25.12.2`（2026-09-06）是官方最新稳定 tag，内核 6.12 | 原生支持 `qualcommax/ipq50xx`，但**不含 NSS**（闭源 blob 无法上游） |
| 已验证的 IPQ5018 + RTL8367S NSS 栈在 `kuncy7/openwrt-nss-edma` `c3po-tag-8021q`（Linux 6.18） | 补丁为 6.18 编写，需回移到 6.12 |
| `VIKINGYFY/immortalwrt` `main` 有 NSS 包，但只有 `ipq6018-nss.dtsi` / `ipq8074-nss.dtsi` | 没有 `ipq5018-nss.dtsi`，不能直接用于本板 |
| 你的原厂 1.0.12 备份里 NSS 固件与全套驱动都在（Linux 4.4.60） | 验证了该 SoC 的 NSS 硬件与固件 blob 可用；驱动需换到新内核 |

本工程选择 **v25.12.2 + kuncy7 IPQ5018 NSS 回移 + HeRockOne 的 WTA301 6.12 板级底座**，最大限度复用真机已验证的部分。

## 工程结构

```
├── README.md                   本文件
├── BASELINE.md                 6.18 → 6.12 回移清单、风险与验证状态
├── feeds.conf.default          ImmortalWrt feeds + kuncy7/nss-packages;ipq50xx-rebase
├── config/
│   ├── hero-2512.config        6.12 WTA301 已实测的基础 .config（190 包）
│   └── fragment.nss            NSS 必需符号叠加片段
├── board/
│   ├── ipq5018-wta301.dts      WTA301 板级 DTS（已加回 N1..N3 NSS 改动）
│   ├── ipq5018-gmac.dtsi       主线 DWMAC + UNIPHY PCS
│   ├── ipq5018-nss.dtsi        由 prepare.sh 从 kuncy7 6.18 树拷贝
│   ├── nss-region-*.dtsi       8 MiB nss_region 的两种写法，自动二选一
│   ├── ipq50xx-device.mk       Device/tplink_wta301（原始 FIT 分区，非 UBI 启动）
│   ├── platform.sh             sysupgrade 分区写入分支
│   ├── base-files/             MAC（90_wta301）+ ART 运行时校准（12-wta301-caldata）
│   └── bdf/                    ★ 从 r1 的 ART 生成的板级 board-2.bin（逐台唯一）
├── patches/
│   ├── kernel-6.12/            0842 uniphy 节点补丁
│   └── fstools/                overlay 卷名补丁
├── scripts/
│   ├── prepare.sh              一键铺树、合并配置、生成报告
│   ├── backport-nss.sh         抽取 6.18 NSS 补丁/包并 dry-run 生成冲突表
│   ├── gen-bdf.py              从自己的 ART 生成 board-2.bin
│   ├── verify-image.sh         产物静态自检
│   └── hero-apply-to-2512.sh   参考：HeRockOne 原装脚本（只读参考）
└── .github/workflows/build.yml Actions 云编译
```

## 使用方法

### 1. 云编译（推荐）

把本目录推到自己的公开 GitHub 仓库 → `Actions → Build WTA301 ImmortalWrt v25.12.2 + NSS (6.12 backport) → Run workflow`。
产物在 Artifacts：`*wta301*sysupgrade.bin` + `BACKPORT-REPORT.md`。

**回家继续**：先读 `BUILD-LOG.md`（迭代日志 + rebase 方法 + 下一关预判），再按它的清单走。
本机直连 GitHub 被限速时，用 `gh run download <run-id>` 只拉最终产物；完整日志用
`gh run view <run-id> --log > run.log`。

### 2. 本地准备与编译

> 国内直连 github.com 可能只有几 KB/s；本工程已验证 `https://gh-proxy.com/https://github.com/...` 可用（约 170 KB/s）。
> 可先手工把 tarball 放到 `build/immortalwrt` 和 `build/kuncy7`，`prepare.sh` 检测到目录已存在就不会重复拉取。

```bash
bash scripts/prepare.sh
cat BACKPORT-REPORT.md          # 逐条看 6.12 补丁冲突
cd build/immortalwrt && make -j$(nproc)
bash ../scripts/verify-image.sh bin/targets/qualcommax/ipq50xx/*wta301*sysupgrade.bin \
     build_dir/target-aarch64_cortex-a53_musl/root-qualcommax
```

### 2b. 离线编译（Linux 开发机断网）

离线 tar 包内已带好 `build/immortalwrt`（含 `feeds/`、`feeds.conf.default`、最终 `.config`、`dl/` 678 MB 全部源码包）、
`build/kuncy7`、`build/hero`、`patches/` 与构建日志/固件。解包后直接：

```bash
cd <解包目录>/repo/build/immortalwrt
make -j$(nproc) V=s            # 不要先跑 feeds update / prepare.sh，离线只需本地已有文件
```

若改了 `board/bdf/`（换另外两台的 ART BDF），把新 BDF 拷到
`build/immortalwrt/target/linux/qualcommax/ipq50xx/base-files/lib/firmware/ath11k/{IPQ5018,QCN6122}/hw1.0/board-2.bin`
后重新 `make target/linux/install`（或 `make -j$(nproc)`）即可，不需要网络。

### 3. 换到另外两台机器

`board/bdf/` 里的 `board-2.bin` 是从 **r1（MAC `04:F9:F8:7C:B6:6F`）** 的 `mtd2_art.bin` 生成的，**逐台唯一，严禁跨机混用**。给 master / r2 构建时，先各自导 ART 再重生成：

```bash
python3 scripts/gen-bdf.py --art /path/to/<这台机器的>_mtd2_art.bin --outdir board/bdf
```

## 刷机前置与风险

- **首次刷入不死 u-boot 仍需以 TTL 串口作为兜底**；原厂 Web failsafe 要 TP RSA 签名，自制包进不去。
- WTA301 只有 256 MiB 内存，空闲仅约 40 MiB；`CONFIG_NSS_MEM_PROFILE_LOW=y` 与 8 MiB `nss_region` 必须保留，ath11k 环大小也需 256 MiB profile 补丁。
- CPU 口是 SGMII 1 Gbps，NSS 收益是把 CPU 从 ~80% 压到个位数，不是突破千兆。
- 刷前完整备份 `mtd1 factory_info`、`mtd2 art`、`mtd14 boot_flag` 及两个槽。

## 致谢

- `immortalwrt/immortalwrt` v25.12.2
- `kuncy7/openwrt-nss-edma` `c3po-tag-8021q` 与 `kuncy7/nss-packages` `ipq50xx-rebase`
- `HeRockOne/TP-Link-WTA301-OpenWrt`（WTA301 6.12 板级与实测记录）
