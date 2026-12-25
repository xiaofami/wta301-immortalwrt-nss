# TP-Link WTA301 原厂固件、启动链与官改研究档案

本仓库整理 **TP-Link WTA301（WTA301scv1，硬件 1.1，电信定制）** 的原厂固件、双槽启动机制、OEM 分支差异、
三台设备备份分析与官方固件基础修改（官改）研究。

> **原 ImmortalWrt 编译项目（v25.12.2 + IPQ5018 NSS 6.12 回移）已作废。**
> 旧代码在分支 `archive/immortalwrt-build` 和标签 `immortalwrt-build-final`（最后提交 `46f4535`）。
> 作废原因与复盘见 [`docs/06-immortalwrt-postmortem.md`](docs/06-immortalwrt-postmortem.md)。
> 仓库名 `wta301-immortalwrt-nss` 是历史遗留名称，当前内容已与原编译项目无关。

本档案所有逆向、构建与官改均为离线研究，**没有把任何自编/官改镜像写入过实机**。
三台设备逐台唯一的 `factory_info`、`art`、`rootfs_data`、完整 MAC/SN、登录口令及含测试口令的官改成品
均未上传到本仓库（原因见 [`docs/05-stock-backups.md`](docs/05-stock-backups.md)）。

---

## 目录

| 文档 | 内容 |
|---|---|
| [`docs/01-hardware.md`](docs/01-hardware.md) | 硬件规格、实机只读调查、GPIO/串口/按键、内存与分区、软件栈 |
| [`docs/02-firmware-branches.md`](docs/02-firmware-branches.md) | 原厂固件逐包分析、容器格式、DTB 矩阵、OEM 分支、1.0.18 与易展 2.0、Web 升级校验 |
| [`docs/03-boot-chain.md`](docs/03-boot-chain.md) | 一级/二级 u-boot、`boot_flag`、双镜像校验、槽头字段、md5 规则、1.0.18 启动判定 |
| [`docs/04-official-mod.md`](docs/04-official-mod.md) | 官改路线：1.0.12mod、1.0.18 原样封装、槽镜像构造、TTL/无 TTL 流程、风险与检查清单 |
| [`docs/05-stock-backups.md`](docs/05-stock-backups.md) | 三台全分区备份：分区表、逐分区内容、活动/非活动槽、逐台唯一数据 |
| [`docs/06-immortalwrt-postmortem.md`](docs/06-immortalwrt-postmortem.md) | 已作废的 ImmortalWrt 6.12 + NSS 编译路线复盘 |
| [`docs/07-evidence-index.md`](docs/07-evidence-index.md) | 证据等级、复现命令、校验值、原始材料索引、未验证项 |
| [`docs/08-faq-and-checklist.md`](docs/08-faq-and-checklist.md) | FAQ、刷机前/后检查清单、故障排查、风险矩阵、术语表 |
| [`docs/09-appendix-data.md`](docs/09-appendix-data.md) | 附录：槽头 hexdump、DTB 差异、插件/模块清单、OEM 字段、文件差异统计 |
| [`docs/10-stable-1012-plan.md`](docs/10-stable-1012-plan.md) | 基于现有 1.0.12 的稳定使用方案：只改 overlay、风险对比、可选储备镜像 |

配套目录：

| 目录 | 内容 |
|---|---|
| [`firmware/`](firmware/) | 4 个用户提供的官方升级包 + 三台共有的 1.0.12 scv1 基线 + 校验值 |
| [`official-mod/`](official-mod/) | 官改构建脚本、`mtd` 工具、`bootflag` 文件；成品镜像不在公开仓库 |
| [`tools/`](tools/) | `firmware_inspect.py`（官方包拆解分析）、`verify_slot_image.py`（槽镜像校验） |

---

## 原厂固件一览

`firmware/` 中的 4 个官方 `.bin` 都是 `55 AA 4C 5E` 易展工厂容器（17,302,016 B），**不能整包写入 Flash**。

| 文件 | 版本 | 结论 |
|---|---|---|
| `WTA301_telecom_v1.1_1.0.18.bin` | 1.0.18 / 230608 | A 组；实验候选 |
| `wta301e3tyv1_1.0.10.bin` | 1.0.10 / 240415 | B 组；不通用 |
| `wta301e3tymesh3v1_2.0.2.bin` | 2.0.2 / 241204 | B 组；需适配 DTB |
| `wta301shv1_2.1.2_xiaoyi.bin` | 2.1.2 / 241204 | B 组；不通用 |

三台设备实际运行的 **1.0.12 scv1**（`WTA301scv1` / prodId `0x30101151`）的 kernel FIT 与 rootfs 三台逐字节相同，
放在 `firmware/scv1-1.0.12-baseline/`。完整校验值见 [`firmware/README.md`](firmware/README.md) 与
[`docs/07-evidence-index.md`](docs/07-evidence-index.md)。

核心结论：

- 4 个官方包的 OEM 都是 `WTA301v1`（prodId 各不相同），没有一个是 `WTA301scv1`；官方 Web 升级的
  prodId/PN/HwID + RSA-1024 签名校验会拒绝它们，自编/官改包也无法过官方 Web。
- 只有 **1.0.18** 的 3 个 DTB 与三台 scv1 的 1.0.12 逐字节相同（A 组）；
  1.0.10、2.0.2、2.1.2 是另一套 DTB（B 组），MP03.1 严重错配，MP02.1 仍有 44 项 GPIO/PHY 等差异。
- 1.0.18 带易展/Mesh 2.0 逻辑：`dms` 有 1.0.12 没有的 `mesh2.0` 字符串，插件为 2022 版并新增
  `multiband_wds`、`wired_extender`；但它是 2023-06 构建（比 1.0.12 的 2023-12 更早），且 OEM 分支不同。

---

## 启动链摘要

```
BootROM
  └─ 一级 u-boot（mtd0 factory_boot；内含 32 位 ARM ELF 加载到 0x4a920000）
       ├─ 读 boot_flag @0x04000000：55 AA 42 46 00 00 00 01/02
       ├─ 01 → 先验低槽 image_1（tphdr 0x800000 / u-boot 0x700000 / kernel 0x880000 / rootfs 0xFC0000）
       │  02 → 先验高槽 image_2（tphdr 0x4800000 / u-boot 0x4700000 / kernel 0x4880000 / rootfs 0x4FC0000）
       ├─ 单槽校验：头部几何 + md5(u-boot 0x40000)=+0x90 + md5(kernel 0x400000‖rootfs 0xC00000)=+0xa0
       ├─ 首选槽失败 → 验另一槽；另一槽通过则自动改写 boot_flag 并启动它；两槽都失败进 failsafe
       └─ 通过 → 解压该槽 u-boot 到 0x49900000 并跳转
  └─ 二级 u-boot（normal_boot；高/低槽两版本解压后仅版本时间 8 字节不同）
       ├─ bootipq 再读 boot_flag → 读槽头（0x800000 或 0x4800000）取 +0x58 kernel_off、+0x5c kernel_len
       ├─ nand read 到 0x44000000 → bootm（不校验 md5，不加载 rootfs）
       └─ FIT 含 config@mp02.1/03.1/03.3；原厂 u-boot 按板型选 config@mp03.1
  └─ 内核 4.4.60
       ├─ 内置 cmdline：root=/dev/mtdblock6 rootfstype=squashfs ubi.mtd=7 ubi.mtd=3 rootwait swiotlb=1
       ├─ 内核按活跃槽选分区表（Booting from image_1/image_2(partition table)）
       └─ 挂载活跃槽 rootfs；overlay=rootfs_data（mtd7）、config（mtd3）
```

**关键规则**：槽头 `+0x90` 必须等于**目标槽自己的** u-boot md5；三台非活跃槽 u-boot 都是 `6a778510…`，
但 r1 非活跃槽是高槽、master/r2 是非活跃低槽，几何不同。`+0xa0` 按 `kernel 4 MiB ‖ rootfs 12 MiB` 重算。
之前误用 master 活跃高槽 `mtd8` 头（`+0x90=f56b29c9…`）构建 r1 高槽镜像，会被一级 u-boot 判 image_2 失败并自动回退原
1.0.12（不会变砖，也进不了 1.0.18）；现已按 r1 自己的 `mtd13` 头重建。详见 [`docs/03-boot-chain.md`](docs/03-boot-chain.md)。

**1.0.18 能否启动**：修正后的槽镜像在引导链层面应能通过校验、进入 1.0.18 内核并挂载 1.0.18 rootfs；
但 1.0.18 是另一 OEM 分支、旧 overlay 兼容与无线/Mesh/NSS 行为未上机验证。一级 u-boot 只在槽头/u-boot/payload
校验失败时自动回退；校验通过后的内核 panic、挂载失败、网络不通不会自动回退，无 TTL 时存在失联风险。

---

## 官改研究摘要

详见 [`docs/04-official-mod.md`](docs/04-official-mod.md)。要点：

- 路线：保留原厂 4.4.60 内核 FIT、DTB、两级 u-boot、NSS/ECM/RTL8367S 驱动与固件，**只改 SquashFS rootfs**，重签槽头 `+0xa0`。
- 基线：三台共同的 1.0.12 scv1。实验：1.0.18 原样 kernel+rootfs。
- 1.0.12mod 改动：加 armel/musl dropbear 2017.75-5、`/etc/init.d/dropbear`（`-R -p 22`）与 `S51dropbear`、
  `/etc/profile` 去掉 `psh`、root 密码哈希改为原持久化方案测试口令（公开文档不展示）、`/etc/wta301-mod-release`。
  重打包 SquashFS 4.0/xz/256K：11,608,064 B（used `0xb11c74`），余量 974,848 B。
- 槽镜像：`0x13C0000` 字节（`tphdr 0x20000` + `0x60000` 填充 + `kernel 0x400000` + `rootfs 0xC00000`），
  只改槽头 `+0xa0`；不写 u-boot、不碰活跃槽与 mtd0/1/2/14（切槽前）。
- 1.0.18 加 dropbear 重压缩后 12,685,312 B 超过 12 MiB 槽上限，只能用原样官方 rootfs（12,210,652 B）。
- 无 TTL 方案：root 系统内用 LEDE 17.01.7 armel `mtd` 工具写 `/dev/mtd13`（非活跃聚合区），回读 md5 后再写
  `/dev/mtd14` 切 `boot_flag`；工具仅做了离线依赖/符号检查，未在真机运行。未执行任何刷写。

---

## 安全与声明

- 公开资料不含三台设备的唯一数据（`mtd1 factory_info`、`mtd2 art`、`mtd3 config`、`mtd7 rootfs_data` 等）、
  完整 MAC/SN、Wi-Fi 凭据、登录口令或 shadow 哈希；角色用 `master` / `r1` / `r2` 代号，MAC 仅保留前缀。
- 三台设备各有唯一 ART 校准与 factory_info，**严禁跨机混用**；恢复/刷写时按物理槽位/槽头判断，不要只看 `mtdX` 编号。
- 本档案不是刷机建议。任何 NAND 写入都有风险，需自行备份并准备 TTL 恢复手段；禁止 `dd of=/dev/mtd*`。

原厂固件包由用户提供（哈希、来源见 `firmware/`）；三台只读调查、全分区备份、mtd0 反汇编与 1.0.18 兼容性核对
于 2026-12-25 完成。外部交叉参考：HeRockOne 的 WTA301 移植文档、`kuncy7` 的 IPQ5018 NSS 树（旧路线，仅复盘）。
