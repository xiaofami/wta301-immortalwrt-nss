# 构建迭代日志（2026-12-24）

> 目标：ImmortalWrt `v25.12.2`（Linux 6.12）+ IPQ5018 NSS 回移 + TP-Link WTA301。
> 本文件是**活文档**：每轮 CI 结果、修了什么、学到什么，回家接着干从这里开始。

## 当前状态速览

| 项 | 状态 |
|---|---|
| 工程骨架 / 板级文件 / BDF（r1 ART 生成） | ✅ 就绪 |
| 6.12 基座（0920-0926 uniphy/dwmac/realktek DSA） | ✅ 全部成功应用 |
| feeds（packages/luci 等钉 `openwrt-25.12` + nss feed 全套注册） | ✅ 已修复（`feeds update -a`） |
| NSS 内核补丁回移（0920-0969） | ✅ 全部应用并编译通过（部分 fuzz/offset，见 `BACKPORT-REPORT.md`） |
| NSS 用户态包（drv/ecm/clients/qca8337-nss/nss-tools） | ✅ 编译进镜像（manifest 224 包，已瘦身） |
| 本地整包 `make -j6 V=s` | ✅ `rc=0`（2026-12-25 build12，`logs/build12.log`；含 fstools overlay 修复） |
| 可刷固件（scv1 适配版） | ✅ sysupgrade 16,077,083 B + initramfs 15,811,672 B；静态校验 PASS |
| DTS / FIT / rootfs 刷前阻塞项 | ✅ scv1 GPIO 适配、FIT 双配置、rootfs 11,764,736 B（余量 818,176 B） |
| 真机启动 / NSS 实际卸载 | ⏳ 未上机（先 r1 + TTL/kit 验证） |

本地构建结果与已知缺口（Wi-Fi offload 未编译、RTL8365S tag_8021q 未回移）见 `BUILD-READINESS.md`。

## 云编译使用

```bash
# 触发：push 到 main 自动跑，或 Actions 页面手动 Run workflow
gh run list --limit 3                       # 看最近构建
gh run watch <run-id> --exit-status         # 跟踪（本机网络抖动时多试几次）
gh run view <run-id> --log > run.log        # 拉完整日志（run 结束后才可用）
gh run download <run-id> -n wta301-immortalwrt-nss   # 拉固件产物（成功才有）
```

定位内核补丁失败：`grep -nE 'FAILED at|Patch failed' run.log`；
定位软件包编译失败：`grep -nE 'ERROR: package|collect2: error' run.log`。

## 迭代记录

### R1（run 51497890900，56m，❌）
- 首轮只放了 kuncy7 的 6.18 原版补丁。
- 卡点：`0951-net-pcs-Enable-for-QCA-UNIPHY-PCS-driver.patch` 在 `drivers/net/pcs/Makefile` hunk 失败。
- 教训：**Linux 6.12 没有 `pcs-qca-uniphy.c`**，该驱动必须从别处补。

### R2（run 51513951273，51m，❌）
- 修复：引入 HeRockOne 的 6.12 基座（`0920-0926` 七补丁 + `files/` 里的
  `pcs-qca-uniphy.c`、`dwmac-ipq5018.c`、realtek DSA 拆分版、qca-uniphy dt-bindings），
  全部按 6.12 重命名编号 `0920-0926`。
- 卡点：`0958a-refuse-ring` hunk 失败（6.18 的 `stmmac_reinit_queues` 有 `xmit_qdisc`，6.12 没有）。
- 教训：kuncy7 树里 `0956`/`0957`/`0958` 能直接打上（0926 铺垫起效）；`0958a` 起要 rebase。
- 又发现：**`feeds update -i` 只建索引不下载**，导致 LuCI 和 NSS feed 全没装
  （warning 里满屏 `kmod-qca-nss-drv does not exist` 的根因）。

### R3（run 51522092166，47m，❌）
- 修复：`feeds update -a`（NSS 全套包注册成功 ✓）；`0958a-refuse` 按 6.12 上下文重写 ✓。
- 卡点：`0958c` hunk #5 失败（`stmmac_xmit` 声明块上下文，6.18 独有 `u32 tx_coal, sdu_len;`）。
- 教训：toolchain 缓存上线（每轮省 ~45 分钟）。

### R4（run 51528747524，38m，❌）
- 尝试：`0958c` 修正版 + 顺序模拟报告。
- 卡点：**`0958c` 修正版没进仓库**——commit 在文件写盘之前打的（时序失误），CI 仍用 6.18 原版。
- 教训：push 前用 `git show --stat HEAD` 确认改动真的进了提交。

### R5（run 51535099478，47m，❌）
- 修复：`0958c` 修正版真正入库；模拟树改为「复制 NSS 补丁之后」构建。
- 卡点：`0958c` hunk #5 仍失败（FAILED at 4894）。
- 教训：模拟树的 KSRC 来自 `make target/linux/prepare`，而该步骤因 `0958c` 失败产生
  **半应用状态的树**——模拟结果失真。且 CI 树的 `stmmac_xmit` 声明块与纯 6.12 存在
  ImmortalWrt backport 差异，手工拼统一大 hunk 不可靠。

### R6（run 51543302719，🔄 进行中）
- 修复：
  1. `0958c` 的 xmit hunk **拆成两个最小上下文 hunk**（A：在 `stmmac_tx_queue *tx_q` 后
     插入 `owner` 声明；B：替换 `READ_ONCE(dp_owner)` 两行为 acquire 版），不再依赖声明块布局；
     本地干净序列模拟 7/7 hunk 全部成功。
  2. 模拟树构建移到补丁复制之后（R5 的教训）。
- 预期：过了 `0958c` 之后下一个候选失败点是 `0958d`（`stmmac_get_stats64`/`xsk_wakeup`）
  和 `0959a/b`（net/dsa tag_8021q）。

### R7–R10（本地编译，2026-12-25，✅ `make -j6 V=s` rc=0）

在机械盘上的 Lima VM 里用本地缓存做全量编译，逐轮修到出包：

- **R7**：`0960` 补丁的 `net/ipv6/route.c` 5 个 hunk 全部按 6.12.103 重写（旧版 fuzz 错位导致
  `'cmd' undeclared`，且 hunk #4/#5 丢失）；`prepare.sh` 在 step 10 前重新灌 `.config` + `fragment.nss`
  （`make target/linux/prepare` 曾把 NSS 符号静默丢掉）；新增 step 9b 把 `patches/nss-6.12/` 覆盖补丁拷进
  `feeds/nss/<pkg>/patches/`；`backport-nss.sh` 补上 `package/kernel/qca8337-nss`
  （`nss-tools-dwmac` 依赖 `kmod-qca8337-nss`）。
- **R8**：`feeds.conf.default` 全部钉到 `openwrt-25.12`（原 master feed 的
  `ucode-2026.01.16` 与 `luci-base` 的 `ucode>=2026.02.27` 冲突）；`patches/nss-6.12/` 修复
  `qca-nss-drv` 的 6.12 skb recycle 版本守卫和 `qca-nss-clients` 在 6.12 上不存在的
  `timer_container_of`；`prepare.sh` 自动给 `kmod-ipt-ipopt` 加 `+kmod-nf-conntrack`
  （`0963` 让 `xt_DSCP.ko` 依赖 `nf_conntrack`）。
- **R9**：DTS 打包失败：kuncy7 6.18 树的 `ipq5018-ess.dtsi` 覆盖了 6.12 版本，缺少
  `dt-bindings/net/qcom-ipq-ess.h` 导致 `MAC_MODE_SGMII_CHANNEL0` 未定义；`prepare.sh` 在叠加后
  `git checkout` 恢复 6.12 的 `target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/`。
  随后 WTA301 自己的 DTB 报 `ipq5018-wta301.dts:644` 语法错误：6.12 的 `ipq5018.dtsi`
  `reserved-memory` 节点没有 label，追加的 `&reserved-memory` 引用改为路径引用
  `&{/reserved-memory}`（`board/nss-region-no-label.dtsi`）。
- **R10**：`make -j6 V=s` rc=0，生成 sysupgrade（tar：FIT kernel + squashfs rootfs）和 initramfs FIT；
  `scripts/verify-image.sh` 也一并修了（原先只认 FIT，误判 sysupgrade tar；ECM 模块名是 `ecm.ko`），
  两个产物静态校验 PASS。
- **仍未验证**：真机刷写/启动/NSS 实际卸载/Wi-Fi offload。已知缺口见 `BUILD-READINESS.md`
  与 `BACKPORT-REPORT.md`。

### R11（2026-12-25，刷前 4 个硬阻塞修复 + 重编，✅ `make -j6 V=s` rc=0）

根据 `/139/WTA301-backup/onddevice/` 三台实机只读调查与刷前核对结果：

- **DTS scv1 适配**：UART 改为 gpio20/21 `blsp0_uart0`（原为 S7 的 gpio28/29 `blsp0_uart1`）；
  Reset/WPS 按键改为 gpio32/gpio31；LED 只保留已确认的 gpio19 `green:system`（去掉未确认的
  gpio10/11/13/38，`90_wta301` 去掉对应 netdev trigger）；GPIO29（RTL8367S 复位，高有效）与
  GPIO39（PHY 复位，高有效）用 gpio-hog 保持低电平释放，不再把 GPIO29 当 UART TX；MDIO 36/37
  驱动强度/上拉按 stock `mdio_pinmux`。
- **FIT 双配置**：新增可复现补丁 `patches/build/0001-mkits-support-extra-fit-configs.patch`
  （`scripts/mkits.sh` + `include/image-commands.mk` + `include/image.mk`），设备定义
  `DEVICE_DTS_CONFIG := config@mp03.1`、`DEVICE_DTS_CONFIG_ALIASES := config@mp02.1`；
  `mkimage -l` 确认默认 `config@mp03.1`，同时含 `config@mp02.1`，兼容原厂 u-boot 与 HeRockOne kit。
- **rootfs 瘦身**：WTA301 无 USB、CPU 定频——`board/ipq50xx-device.mk` 加负包并从
  `config/fragment.nss` 禁用 automount（及其 e2fsprogs/ext4/exfat/vfat/ntfs3/USB-storage/block-mount
  依赖链）、kmod-usb3/dwc3/xhci、losetup、cpufreq 及 LuCI、Argon 主题。manifest 252 → 224 包，
  rootfs squashfs 12,796,928 → **11,764,736 B**（0xc00000 = 12,582,912，余量 818,176 B）。
- **重出包**：`build11.log` rc=0；sysupgrade 16,077,083 B（sha256 `40f9686c…`）、initramfs 15,811,672 B；
  `scripts/verify-image.sh` 增加 kernel/rootfs 分区上限和 FIT 双配置检查，全部 PASS。
- **FLASH-GUIDE 槽位逻辑修正**：OpenWrt 固定高槽 A；kit/二级 u-boot 先试高槽；
  r1（flag=01）可直接写高槽；master/r2（flag=02）必须先切低槽原厂（`setflag --value 1`）→ 写高槽 →
  切回 02（`setflag --value 2`）；不能只写低槽。首次验证顺序：先 r1 + TTL/kit，master/r2 用各自 ART BDF。
- **仍未验证**：真机上电/串口/按键/LED/DSA/NSS 实际卸载；Wi-Fi offload 未编入；RTL8367S family C
  的 tag_8021q/family-D 补丁仍未回移。

### R12（2026-12-25，原厂对照 + fstools overlay 持久化修复，✅ `make -j6 V=s` rc=0）

- 对照原厂 scv1 DT 逐项核对时发现一个低级漏项：`patches/fstools/0001-fstools-honor-fstools_overlay_name.patch`
  一直在仓库里但 `prepare.sh` 没拷进构建树；`mount_root done()`/`factoryreset` 仍写死找 `rootfs_data`，
  自定义 overlay 卷 `wta301data` 永远不写 `FS_STATE_READY`，**每次重启都会清空 overlay（配置和已装插件全丢），
  长按 reset 恢复出厂也会失败**。已在 `prepare.sh` 补上拷贝，`make package/system/fstools/clean` 后重编；
  新镜像 `mount_root`/`factoryreset` 源码与二进制均已确认包含修复（`volume_find(dataname)`、字符串
  `overlay volume not found`）。
- 生成空 UBI overlay 镜像 `ubi_rootfs_data3_wta301data.img`（1,966,080 B，md5 `7a8b003252c3cedd75169164374e8dee`），
  供纯原厂直刷路线写到 `0x1bc0000`（36.25 MiB 分区，UBIFS 可用约 27.9 MiB）；走 HeRockOne 完整包/kit 路线则已自带该卷。
- 完成原厂 vs 本包核对：一致项与保留差异记入 `BUILD-READINESS.md`「Stock vs built comparison」。
  最大待真机验证项：原厂 `forced-speed=2500`（HSGMII 2.5G）vs 本包 mainline 1G SGMII fixed-link；
  Wi-Fi 保留 52 MiB q6_region（原厂 MP03.1 为 69 MiB + 第二颗 QCN6122 子区，单颗 QCN6122 用不到）。
- build12 新哈希：sysupgrade 16,077,083 B sha256 `c2fba803…` md5 `7089016b…`；
  initramfs 15,811,584 B sha256 `038468e4…` md5 `999c8c73…`。

## 回家继续清单

1. `gh run list` 看最新一轮结果；若 ❌，拉日志 `grep -E 'FAILED at|Patch failed'` 找下一个补丁。
2. rebase 方法（已验证有效）：
   - `gh api repos/kuncy7/openwrt-nss-edma/contents/target/linux/qualcommax/patches-6.18/<补丁名>?ref=c3po-tag-8021q --jq .content | base64 -d` 拿原版；
   - 在干净 6.12 文件上按序列应用 `0924 → 0956 → 0957 → 0958 → 0958a×2 → 0958b` 后，
     对目标补丁 dry-run，用 python 精确改写失败 hunk（参考 `0958a-refuse` 与 `0958c` 拆分版）；
   - 把 6.12 适配版放进 `patches/kernel-6.12/`（同名文件优先于 kuncy7 原版，`backport-nss.sh` 已支持）。
3. 内核补丁全绿后，下一关大概率是：
   - `qca-nss-drv` / `qca-nss-ecm` / `qca-nss-clients` 的 6.18 兼容补丁队列在 6.12 上的编译错误
     （feed 里 `0000-treewide-build-only-for-Linux-6.18-and-7.3.patch` 需要重写成 6.12 版）；
   - `qca-dwmac-nss` 胶水模块对 6.12 stmmac 内部 API 的适配；
   - `.config` 符号核对（`make defconfig` 后逐个确认 `CONFIG_PACKAGE_kmod-qca-nss-drv` 等仍是 `=y`）。
4. 编译通过 ≠ 可用：真机刷写前重读 `README.md` 的「刷机前置与风险」，
   TTL 兜底、双槽备份、逐台 BDF 三件事一个都不能省。

## 网络与环境备忘（本机）

- 本机直连 github.com 仅 ~5-8 KB/s；`https://gh-proxy.com/https://github.com/...` 约 70-170 KB/s 可用。
- 大仓库建议走云端（Actions 内网秒拉）；本机只需 `gh run download` 拉最终固件（~15MB）。
- `gh`/api.github.com 偶发 `TLS handshake timeout`，重试即可，不是认证问题。
