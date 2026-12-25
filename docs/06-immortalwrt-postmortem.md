# 06 已作废的 ImmortalWrt 6.12 + NSS 编译路线复盘

> 状态：**已作废、停止维护**。本仓库 `main` 已转为原厂固件与研究档案。旧代码保留在 git 历史：
> 最后提交 `46f45358f65bc99468ecad92c36a8628dacc2e22`（2026-12-25）；分支 `archive/immortalwrt-build`；
> 标签 `immortalwrt-build-final`。原 GitHub Actions 编译工作流已从 `main` 移除。

## 1. 原目标

为 `TP-Link WTA301`（IPQ5018 + 单 QCN6122 + RTL8367S，256 MiB RAM / 128 MiB NAND，三台 `WTA301scv1`）
构建 ImmortalWrt `v25.12.2`（Linux 6.12）+ **Qualcomm NSS 硬件卸载** 固件：

- 以 `immortalwrt/immortalwrt` `v25.12.2` 为底；
- 将 `kuncy7/openwrt-nss-edma`（Linux 6.18 代）的 IPQ5018 NSS 栈回移到 6.12；
- 结合 `HeRockOne/TP-Link-WTA301-OpenWrt` 的板级底座与实测；
- 让 OpenWrt 获得接近原厂的 NSS 转发/Wi-Fi 卸载能力。

## 2. 实际完成的工作（build12 为止）

这些工作已保存在旧分支/提交中，下列数字均有当时的日志/产物作依据。

### 2.1 编译与补丁

- 修复了 0960/0963 内核补丁的 hunks/上下文、`qca-nss-ecm` 与 netfilter 依赖（`ipt-ipopt` 增加 `kmod-nf-conntrack`）；
- feeds 钉在 `openwrt-25.12`，NSS feed 使用 `kuncy7/nss-packages;ipq50xx-rebase`，`nss-6.12` 覆盖补丁
  （`qca-nss-drv` 的 skb recycle 版本保护、`qca-nss-clients` 的 timer 兼容）；
- 增加 `qca8337-nss` 等 NSS 包，处理 256 MiB 内存的 `CONFIG_NSS_MEM_PROFILE_LOW` 与 8 MiB `nss_region`；
- 本地 Lima VM（Ubuntu 24.04.5 aarch64）`make -j6 V=s` 最终 exit 0（build12）；
- 产物（本地编译，从未在 WTA301 上启动）：
  - `sysupgrade.bin`：16,077,083 B，SHA-256 `c2fba8033c74c19dba793b5cef17c854a610a9281a8180e278a55493e43959a1`；
  - `initramfs-uImage.itb`：15,811,584 B，SHA-256 `038468e46fe2dcce7884e94f54aad8b8108ea75486ca83c9e262076df34ee146`；
  - GitHub Actions 端本次没有复现成功（多次 failure，最终运行失败）；只有本地 VM 产物。
- 离线 tar（约 869 MB）与产物曾放到用户 OpenList 的 `/139/WTA301-build/scv1/`。

### 2.2 scv1 板级适配

基于三台实机只读调查修正了 HeRockOne 底座的 GPIO/串口/交换机复位：

| 项 | HeRockOne 板 | scv1 实机修正 |
|---|---|---|
| 调试串口 | GPIO28/29（`blsp0_uart1`） | GPIO20/21（`blsp0_uart0`，`serial@78af000`） |
| Reset / WPS 键 | GPIO20 / GPIO17 | GPIO32 / GPIO31 |
| 交换机复位 | 未处理（原样 GPIO26） | GPIO29（`rtl-instace switch-reset-gpio`），gpio-hog 释放 |
| PHY 复位 | 未描述 | GPIO39（`mdio@90000 phy-reset-gpio`），gpio-hog 释放 |
| LED | 5 个 GPIO | 仅确认 GPIO19（mesh_led_pin）；其余未确认，不导出 |
| 无线 | 单 QCN6122 | 一致（4 个 BDF 地址/board_id 等） |

### 2.3 FIT 与 rootfs

- 原厂 scv1 u-boot 会选 `config@mp03.1`，而 mkits 生成的 FIT 只有 `config@mp02.1` → 给 `mkits.sh` 打补丁支持额外 config：
  FIT 同时带 `config@mp03.1`（default）与 `config@mp02.1`（供 HeRockOne kit/旧工具）；
- rootfs 从 252 包瘦身到 224 包（去掉本机无 USB、存储/cpufreq、argon 主题等无用包）：rootfs 12,796,928 → 11,764,736 B，
  落入 12 MiB 分区（余量 818,176 B）；
- 修复 fstools：给 `fstools` 打 `fstools_overlay_name` 补丁（`mount_root`/`factoryreset` 支持自定义 overlay 卷名
  `wta301data`），补丁此前被 `prepare.sh` 漏装，导致 overlay 每次重启异常/重置失败；build12 已重新编译并修复；
- `scripts/verify-image.sh` 静态校验 PASS（NSS 模块/固件/BDF/init、分区尺寸、双 FIT config 等）。

### 2.4 补丁与产物细节（build11/build12）

```text
内核补丁（target/linux/qualcommax/patches-6.12/）：
  0920–0926  IPQ5018 UNIPHY / DWMAC / stmmac 基础回移
  0958a/c/e  stmmac 占用、串行化、RX 缓冲释放适配
  0960       qca-nss-ecm CORE（重写 net/ipv6/route.c 的 5 个 hunks）
  0963       qca-nss-ecm netfilter DSCPREMARK（使 xt_DSCP 依赖 nf_conntrack）
  另拷 6.18 原补丁：0956 0957 0958 0958a-keep-PAUSE 0958b 0958d
                    0959a 0959b 0961 0966 0966a 0969（有 fuzz 但可编译）

内核包：qca-dwmac-nss / qca-dsa-nss / rtl8367s-nss / qca8337-nss / nss-tools
NSS feed 覆盖：
  qca-nss-drv/0990-nss_core-allow-linux-6.12-skb-recycle-guard.patch
  qca-nss-clients/0990-timer-container-of-from-timer.patch
```

```text
build11：修复 scv1 DTS（UART 20/21、按键 32/31、LED 19、复位 29/39），
        FIT 默认 config@mp03.1 + config@mp02.1，rootfs 瘦身 252→224 包；
        sysupgrade sha256 40f9686c…，initramfs sha256 43256aab…（未修 fstools 漏补丁）。

build12：prepare.sh 补上 fstools/0001-fstools-honor-fstools_overlay_name.patch，
        重编 fstools，修复 overlay 卷 wta301data 重启清空/ factoryreset；
        sysupgrade 16,077,083 B，sha256 c2fba8033c74c19dba793b5cef17c854a610a9281a8180e278a55493e43959a1，
                  md5 7089016bed46b94c7c624b639378477e；
        initramfs 15,811,584 B，sha256 038468e46fe2dcce7884e94f54aad8b8108ea75486ca83c9e262076df34ee146；
        打包进 root 的 rootfs 11,764,736 B（原 12,796,928 B，省 1,032,192 B），FIT kernel 4,304,132 B。

旧分支提交链（从早到晚）：
  29abdeb → f49d5cc → e8d5462 → ede5c77 → 39063fd → e292f08 → 745c658 → 46f4535
  其中 39063fd 是交接审核对象（当时 GitHub Actions 有 success 记录，后续 push 的 run 多失败）。
离线 tar（39063fd 时）：868,738,361 B，sha256 2d98419cbed66050351323b351aef2426bc52ff053d89ef5ebb8de7c4f4ba488；
  含 build/immortalwrt（feeds/dl 678 MB）、build/kuncy7、build/hero、logs 等。
```

### 2.5 未完成的关键能力（最终导致作废）

1. **Wi-Fi NSS offload 未编入**：`CONFIG_NSS_DRV_WIFIOFFLOAD_ENABLE` 未设置；6.12 的 ath11k/mac80211
   （backports-6.18.39 一系）缺少 kuncy7 基于 backports-7.2 的约 130 个 NSS offload 补丁，
   也没有 `nss_offload` 模块参数；Wi-Fi 走主机路径。
2. **RTL8367S 交换口 NSS 卸载未打通**：WTA301 是 RTL8367S family C（原厂 `rtl8367sc_gsw`），
   6.12 主线 `rtl8365mb` 用 `tag_rtl8_4`；`qca-dsa-nss` 需要 `tag_8021q`（`rtl8365mb-8021q`），
   `rtl8367s-nss` 只支持 family D；6.18 的 `tag_rtl8365mb_8021q`/family-D 系列未回移到 6.12；
   交换口预期仍走主机路径。
3. **从未实机启动/刷入**：镜像只过了静态校验；启动、网口、Wi-Fi、NSS 卸载、内存/稳定性都未验证。
4. GitHub Actions 云编译未完整跑通；构建产物只来自本地离线环境。

## 3. 为什么作废

- **核心价值主张消失**：做这个工程的目的就是利用 NSS 硬件卸载；而 build12 里 Wi-Fi offload 和 RTL8367S 交换口
  offload 都没有真正打通。没有 NSS 的 OpenWrt 6.12 相比原厂 4.4.60 在转发性能上不会有优势，反而失去原厂
  NSS/ECM/交换/无线驱动与校准的成熟配套。
- **原厂固件已内置完整可用的 NSS 栈**，且官方 rootfs 可做“官改”保留全部驱动，只增加 SSH/工具/配置；
  对 WTA301 的实际需求（稳定、NSS、双频、Mesh/易展）来说，官改路线风险更低、收益更确定。
- **工程面代价高**：要把约 130 个 Wi-Fi NSS 补丁从 7.2 backports 回移到 6.12，外加 RTL8367S family C
  的 DSA/8021q/family-D 回移，工作量和不确定性高；即使完成，256 MiB 内存和 12 MiB rootfs 分区也受限。
- 2026-12-25 用户决定放弃 ImmortalWrt 编译项目，把仓库转为原厂固件与官改研究档案（当前仓库）。

## 4. 仍然有效、被保留的知识

- scv1 实机事实：MP03.1 DTB、GPIO/UART/按键/LED/复位、单 QCN6122、RTL8367S、单 GMAC、分区几何、
  `boot_flag`/槽头机制（见 `docs/01-hardware.md`、`docs/03-boot-chain.md`）。
- 1.0.12 与 1.0.18 的 DTB 完全一致、2.0.x 的 DTB 不匹配的结论（见 `docs/02-firmware-branches.md`）。
- 原厂 rootfs 的 fstools/overlay 行为、SquashFS/rootfs 尺寸计算经验（官改仍然用到）。
- 离线编译环境与 NSS 补丁清单可供其他 IPQ5018 板子/后续研究参考；但不再作为本仓库主线。
- 仓库历史中的旧分支仍可检出（`git checkout archive/immortalwrt-build`）；旧产物在用户 OpenList 的 `/139/WTA301-build/scv1/`。

## 5. 教训

- 判断一个“带 NSS”的 OpenWrt 编译成功，不能只看有 `qca-nss-drv.ko`/`ecm.ko` 和 dmesg 加载；必须看
  Wi-Fi offload 配置、ath11k/mac80211 补丁、DSA tagger/family 支持与实际数据路径。仅“能编译出镜像”不等于 NSS 可用。
- 移植现成板级底座时，硬件 GPIO/串口/复位脚必须逐项用实机 DT 核对；HeRockOne 的 S7 板与 scv1 不一致（UART/按键/复位）。
- FIT 的 `default` 配置不等于实机 u-boot 会选的配置；WTA301 原厂 u-boot 选 `config@mp03.1`。
- “原厂 Web 升级”有 RSA 签名与 OEM/PN/HwID 校验，任何自编/官改都不可能从 Web 升级，只能借助已 root 的 mtd 或 TTL。
