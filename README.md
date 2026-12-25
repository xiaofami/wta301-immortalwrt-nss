# TP-Link WTA301 原厂固件、启动链与官改研究档案

本仓库是 **TP-Link WTA301（WTA301scv1，硬件 1.1，电信定制）** 的原厂固件、双槽启动机制、OEM 分支差异与官方固件基础修改（官改）研究档案。

> **重要声明：原 ImmortalWrt 编译项目（`v25.12.2 + IPQ5018 NSS 6.12 回移`）已作废。**
> 作废原因、已完成的编译工作和仍然成立的结论见 [`docs/06-immortalwrt-postmortem.md`](docs/06-immortalwrt-postmortem.md)。
> 旧代码与文档仍在 git 历史中：最后提交 `46f45358f65bc99468ecad92c36a8628dacc2e22`，分支
> `archive/immortalwrt-build`、标签 `immortalwrt-build-final`。
> 本仓库从该提交之后的 `main` 开始改为原厂固件与研究资料库；仓库名 `wta301-immortalwrt-nss` 是历史遗留名称。

本仓库全部实验（拆包、逆向、离线封装、官改）均为离线分析；**没有把任何自编/官改镜像写入过实机**。
研究使用的是三台同型号设备的只读调查与全分区备份。三台设备各自的 `factory_info`、`art`、`rootfs_data` 等唯一数据
**没有上传到本仓库**（原因见 [`docs/05-stock-backups.md`](docs/05-stock-backups.md)）。

---

## 1. 目录

| 路径 | 内容 |
|---|---|
| [`firmware/`](firmware/) | 用户提供的 5 个官方 WTA301 升级包（4 个 `.bin` + 原档 `.7z`/`.rar`），以及三台设备共同的 1.0.12 scv1 原厂基线（kernel FIT + rootfs SquashFS） |
| [`docs/01-hardware.md`](docs/01-hardware.md) | 硬件型号与实机调查：SoC、无线、交换机、GPIO、内存、分区、软件栈 |
| [`docs/02-firmware-branches.md`](docs/02-firmware-branches.md) | 原厂固件逐包分析、容器格式、DTB 矩阵、OEM 分支、1.0.18 与易展 2.0、2.0.2/2.1.2 不通用原因、官方 Web 升级校验 |
| [`docs/03-boot-chain.md`](docs/03-boot-chain.md) | 启动机制详解：一级 u-boot 双镜像校验与自动回退、`boot_flag`、槽头字段、md5 算法、二级 u-boot `bootipq`、内核 cmdline/FIT、活动槽分区表 |
| [`docs/04-official-mod.md`](docs/04-official-mod.md) | 官改固件研究：1.0.12 官改验证版、1.0.18 原样封装、槽镜像构造、TTL 与无 TTL 方案、`mtd` 工具、回退与风险 |
| [`docs/05-stock-backups.md`](docs/05-stock-backups.md) | 三台设备全分区备份分析：逐分区哈希、活动/非活动槽内容、逐台唯一数据与安全警告 |
| [`docs/06-immortalwrt-postmortem.md`](docs/06-immortalwrt-postmortem.md) | 作废的 ImmortalWrt 6.12 + NSS 编译路线复盘：做了什么、为什么放弃 |
| [`docs/07-evidence-index.md`](docs/07-evidence-index.md) | 证据索引、复现命令、产物校验值、未验证项 |
| [`official-mod/`](official-mod/) | 官改研究用到的脚本、`mtd`/`bootflag` 小工具与说明（不含含私人测试口令的成品镜像） |

---

## 2. 原厂固件一览（用户提供）

所有 `.bin` 都是 `55 AA 4C 5E` 易展工厂容器（17,302,016 B），**不是可直接写入 Flash 的槽镜像**。
文件名已按内容/分支规范化，原始来源与哈希见 [`firmware/README.md`](firmware/README.md)。

| 文件 | 版本/构建 | OEM `device` | prodId | 硬件 DTB 组 | 能否直接用于三台 scv1 |
|---|---|---|---|---|---|
| `WTA301_telecom_v1.1_1.0.18.bin` | 1.0.18 / 230608 | `WTA301v1` | `0x30101141` | **A 组**（MP03.1/MP02.1 与 1.0.12 逐字节相同） | ⚠️ 硬件描述匹配，但属另一 OEM 分支、构建早于 1.0.12；仅实验 |
| `wta301e3tyv1_1.0.10.bin` | 1.0.10 / 240415 | `WTA301v1` | `0x30101041` | B 组（与 1.0.12 的 MP03.1 不匹配） | ❌ 不通用 |
| `wta301e3tymesh3v1_2.0.2.bin` | 2.0.2 / 241204 | `WTA301v1` | `0x30101041` | B 组（MP03.1 严重错配，MP02.1 仍有 44 项 GPIO/PHY 差异） | ❌ 原包不通用，需替换 FIT 的 `fdt@mp03.1` 才可能适配 |
| `wta301shv1_2.1.2_xiaoyi.bin` | 2.1.2 / 241204 | `WTA301v1` | `0x30101071` | B 组 | ❌ 不通用 |
| `source-archives/WTA301_v1.1_1.0.18.7z` | 1.0.18 原始压缩包（内含说明书 + 与上表相同的 bin） | — | — | — | 仅存档 |
| `source-archives/wta301_v1.1_xiaoyi_2.1.2.rar` | 2.1.2 小翼管家原始压缩包（内含 bin） | — | — | — | 仅存档 |

三台设备自身运行的是 **1.0.12 Build 231228（`WTA301scv1`，prodId `0x30101151`）**，
不在上述 5 个包里；其原厂 kernel/rootfs 三台逐字节一致，已作为基线放在 `firmware/scv1-1.0.12-baseline/`。

核心结论（详见 [`docs/02-firmware-branches.md`](docs/02-firmware-branches.md)）：

- 官方包 **没有一个是 `WTA301scv1`**；`dms` 的 productId/PN/HwID + RSA-1024 签名校验会拒绝官方 Web 升级。
- 只有 **1.0.18** 的三份 DTB 与三台 scv1 的 1.0.12 逐字节相同；其余 3 个包（1.0.10 / 2.0.2 / 2.1.2）是另一套板级配置，
  直接刷会出现 5G 禁用、交换机复位 GPIO 错误、按键失效等问题，不能作为 scv1 的通用固件。
- “1.0.18 支持易展 2.0”有字符串与插件证据：1.0.18 的 `bin/dms` 有 `mesh2.0` 分支字符串，
  插件为 2022 年版本并新增 `multiband_wds`、`wired_extender`；1.0.12 为更早的 `wds` 插件集。
- 无论哪个包，都只能拆出 kernel/rootfs 后重打包成 TP 槽镜像，经已 root 的 `mtd` 或 TTL u-boot 写入非活跃槽；
  不可能做出能过原厂 Web 升级器的官改包（无私钥）。

---

## 3. 启动机制与 1.0.18 能否启动（摘要）

完整机制、反汇编函数地址与伪代码见 [`docs/03-boot-chain.md`](docs/03-boot-chain.md)。

```
BootROM
  └─ 一级 u-boot（mtd0 factory_boot；mtd0 内 32 位 ELF 加载到 0x4a920000）
       ├─ 读 boot_flag @0x04000000（前 8 字节：55 AA 42 46 00 00 00 01/02）
       ├─ 01 → 先验低槽 image_1（tphdr 0x0800000 / u-boot 0x0700000 / kernel 0x0880000 / rootfs 0x0fc0000）
       │  02 → 先验高槽 image_2（tphdr 0x4800000 / u-boot 0x4700000 / kernel 0x4880000 / rootfs 0x4fc0000）
       ├─ 单槽校验（0x4a962e84）：
       │    · 头部几何：+0x48/+0x4c/+0x50/+0x54/+0x58 与槽常量一致（u-boot 段固定 0x40000、tphdr 固定 0x20000）
       │    · +0x90..+0x9f == md5(u-boot 段 0x40000)
       │    · +0xa0..+0xaf == md5(kernel_len 0x400000 ‖ rootfs_len 0xC00000)
       ├─ 首选槽失败 → 验另一槽；通过则自动改写 boot_flag 并启动另一槽
       └─ 选中槽通过 → 读该槽头 +0x48/+0x4c → LZMA 解压该槽 u-boot 到 0x49900000 → 跳转
  └─ 二级 u-boot（normal_boot，低槽 mtd4 / 高槽 mtd9；解压后仅编译时间 8 字节不同）
       ├─ bootipq 再读 boot_flag → 读 512B 槽头（0x0800000 或 0x4800000）
       ├─ 取 +0x58 kernel_off / +0x5c kernel_len → nand read 到 0x44000000
       ├─ bootm 0x44000000（FIT）— 不校验 +0x90/+0xa0，也不加载 rootfs
       └─ 1.0.18/1.0.12 FIT 都含 config@mp02.1/mp03.1/mp03.3；原厂 u-boot 按板型选 config@mp03.1
  └─ 内核（4.4.60）
       ├─ 内置 cmdline：console=ttyMSM0,115200n8 root=/dev/mtdblock6 rootfstype=squashfs
       │                ubi.mtd=7 ubi.mtd=3 rootwait swiotlb=1 radioScheme=IPQ5018,qcn6122
       ├─ 内核字符串含 Booting from image_1/image_2(partition table)：/proc/mtd 按活跃槽组织
       │   （活跃槽恒为 mtd5 kernel / mtd6 rootfs / mtd8 firmware；另一槽为 mtd10/11/13 *_bak）
       └─ 挂载 /dev/mtdblock6 rootfs + UBI overlay（rootfs_data @mtd7，config @mtd3）
```

**修正后的结论**：用按目标非活跃槽自己的 `mtd13` 头重建的槽镜像，r1 的高槽 1.0.18 与 master/r2 的低槽 1.0.18
在引导链层面都能通过校验并进入 1.0.18 内核与 rootfs。之前构建的 r1 高槽镜像误用了 master 活跃高槽的 `mtd8` 头
（`+0x90=f56b29c9…`），会在校验 image_2 时失败并自动回退原低槽 1.0.12——不会变砖，也进不了 1.0.18。
该项已修正，详见 `docs/03-boot-chain.md` 与 `docs/04-official-mod.md`。

仍需注意：**一级 u-boot 只在槽头/u-boot/payload 校验失败时回退**；若校验通过后内核 panic、rootfs 挂载失败
或启动后网络不通，不会自动切回，无 TTL 时存在失联风险。1.0.18 是 `WTA301v1` 另一 OEM 分支且构建早于 1.0.12，
启动后的网络/无线/Mesh 2.0/旧 overlay 兼容性未上机验证。

---

## 4. 官改固件研究摘要

见 [`docs/04-official-mod.md`](docs/04-official-mod.md)。要点：

- 路线：保留原厂 4.4.60 内核、DTB、u-boot 与 NSS/ECM/RTL8367S 驱动，**只改 SquashFS rootfs**，再重签槽头 `+0xa0`。
- 基线：三台共同的原厂 1.0.12 scv1；备选实验：1.0.18 原样 kernel+rootfs。
- 阶段 1 验证版（1.0.12mod）改动：加入 armel/musl 的 dropbear 2017.75-5、`/etc/init.d/dropbear`（`-R -p 22`）、
  `/etc/profile` 去掉 `psh`、root 密码哈希改为与原持久化方案一致（公开文档不展示口令）、`/etc/wta301-mod-release` 标记。
  rootfs 重新打包为 SquashFS 4.0/xz/256K：11,608,064 B（used `0xb11c74`），在 12 MiB 槽内余量 974,848 B。
- 槽镜像：`tphdr 0x20000` + 0x60000 填充 + kernel 0x400000 + rootfs 0xC00000，共 0x13c0000（20,709,376 B）。
  不写 u-boot；`+0x90` 保持目标槽原有 u-boot md5，`+0xa0 = md5(kernel区 ‖ rootfs区)`。
- 目标槽头必须来自**该设备自己的非活跃槽**（`/dev/mtd13` 前 0x20000）：三台非活跃槽 u-boot 都是 `6a778510…`，
  但 r1 非活跃槽是高槽、master/r2 是低槽，几何字段不同。
- 无 TTL 流程：在已有 root 的系统里用 armel 静态布局的 `mtd` 工具（LEDE 17.01.7）写 `/dev/mtd13`（非活跃聚合区），
  回读 md5 后再写 `/dev/mtd14` 切 `boot_flag`。镜像、工具与详细风险说明见 `docs/04-official-mod.md` 及 OpenList 路径。
- 未执行：所有刷写都只停留在离线方案与文件准备阶段，**没有写入任何设备**。

---

## 5. 安全与数据说明

- 本文档为公开资料，**不包含**三台设备的 `factory_info`、`art` 原始数据、完整 SN/MAC、Wi-Fi 配置/密钥、
  登录口令或 shadow 哈希。分析中必须引用设备时使用 r1 / master / r2 三个角色代号，MAC/SN 已部分打码。
- 三台设备各自的 `mtd1 factory_info`、`mtd2 art`、`mtd3 config`、`mtd7 rootfs_data` 等是**逐台唯一**的，
  禁止跨设备混用（ART 丢失/写错会丢校准；factory_info 含设备 MAC/SN/密钥）。
- 本仓库中的原厂固件为厂商发布的升级包；三台设备的完整备份只保留在研究环境与私有备份中，不随仓库分发。
- 本文档不构成刷机建议；任何写入 NAND 的操作都有风险，需自行备份并准备好 TTL 恢复手段。

---

## 6. 来源与致谢

- 五份原厂固件包由用户提供（2026-12-25 整理入仓），哈希记录见 [`firmware/SHA256SUMS.txt`](firmware/SHA256SUMS.txt)。
- 三台实机只读调查、全分区备份、`mtd0` 反汇编与 1.0.18 兼容性核对均在 2026-12-25 完成。
- 外部参考：HeRockOne 的 WTA301 移植文档（分区/双槽与 TTL 实测）、`kuncy7` 的 IPQ5018 NSS 树（旧 ImmortalWrt 尝试，
  现仅作为复盘资料）。
