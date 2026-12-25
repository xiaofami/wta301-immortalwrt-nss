# 05 三台设备全分区备份与逐分区分析

2026-12-23 对三台 `WTA301scv1` 做了全分区只读备份；2026-12-25 做了只读实机调查与补充核对。
本文整理备份清单、逐分区哈希与内容关系。**备份原始数据不在本公开仓库中**：其中 `mtd1 factory_info`、
`mtd2 art`、`mtd3 config`、`mtd7 rootfs_data` 等包含逐台唯一的 MAC/SN/密钥/无线校准/用户名配置与可能的 Wi-Fi 凭据，
只保存在研究环境与用户的私有存储中。

> 角色：`master`（主节点 / CAP，`boot_flag=02`）、`r1`（RE 1，`boot_flag=01`）、`r2`（RE 2，`boot_flag=02`）。
> 公开文档不写完整 MAC/SN 与登录信息；MAC 仅保留前 3 字节。

## 1. 备份内容

每台目录下包含（文件名为备份时按 `/proc/mtd` 的逻辑编号保存）：

```
mtd0_factory_boot.bin        mtd8_firmware.bin
mtd1_factory_info.bin        mtd9_normal_boot_bak.bin
mtd2_art.bin                 mtd10_kernel_bak.bin
mtd3_config.bin              mtd11_rootfs_bak.bin
mtd4_normal_boot.bin         mtd12_rootfs_data_bak.bin
mtd5_kernel.bin              mtd13_firmware_bak.bin
mtd6_rootfs.bin              mtd14_boot_flag.bin
mtd7_rootfs_data.bin         mtd16_ubi0.bin
MANIFEST.md5 / DEVICE-INFO.txt
```

注意：`/proc/mtd` 的编号是按**活跃槽**摆放的（见 `docs/01-hardware.md` §2.4），所以三台同名文件对应的物理位置
并不完全相同；判断“低槽/高槽”必须结合 `boot_flag` 与槽头 `+0x50` 几何，不能只看 `mtdX` 名字。

三台的 `mtd4/mtd9`（两级 u-boot）、`mtd5/mtd6`（1.0.12 kernel/rootfs）、`mtd10/mtd11`（1.0.8 备份槽）
逐字节一致；`mtd1/mtd2/mtd3/mtd7/mtd12/mtd14（r1 不同）/mtd16` 和聚合区尾部逐台不同。

## 2. 逐分区大小与 MD5

大小为字节；哈希为 MD5，唯一数据只展示前 12 位。

| 文件（逻辑名） | 大小 | master | r1 | r2 | 跨设备相同？ | 说明 |
|---|---:|---|---|---|---|---|
| `mtd0_factory_boot.bin` | 3,932,160 | `c9b4bcfcddc0…` | `72c4bcccf39c…` | `c9b4bcfcddc0…` | master=r2 | 一级引导（含双镜像校验与 Web failsafe） |
| `mtd1_factory_info.bin` | 131,072 | `703a7708e1d8…` | `f45727b4b3e0…` | `b56c6923af15…` | 否 | **逐台唯一**：MAC/SN/PN/密钥等 |
| `mtd2_art.bin` | 131,072 | `6e01e352a90c…` | `6ceb7e57b26f…` | `01202c3c47a7…` | 否 | **逐台唯一**：Wi-Fi 校准/ART |
| `mtd3_config.bin` | 2,097,152 | `e092ec7094d7…` | `322121f22854…` | `6b0af97078e3…` | 否 | 配置 UBI（`ubi.mtd=3`） |
| `mtd4_normal_boot.bin` | 262,144 | `f56b29c93db4…` | `f56b29c93db4…` | `f56b29c93db4…` | 全部 | 活跃槽二级 u-boot（12 月版） |
| `mtd5_kernel.bin` | 4,194,304 | `a81120599dc9…` | `a81120599dc9…` | `a81120599dc9…` | 全部 | 活跃槽 1.0.12 kernel FIT |
| `mtd6_rootfs.bin` | 12,582,912 | `2c36e5412ed7…` | `2c36e5412ed7…` | `2c36e5412ed7…` | 全部 | 活跃槽 1.0.12 rootfs |
| `mtd7_rootfs_data.bin` | 23,068,672 | `20d3f3f7c32a…` | `4654396b66de…` | `eeeb406f229d…` | 否 | 共享 overlay（UBI） |
| `mtd8_firmware.bin` | 39,976,960 | `36c10cf58f11…` | `faf6a367d72f…` | `e1b2c66f5ea2…` | 否 | 活跃槽聚合区（含槽头+kernel+rootfs+尾部数据） |
| `mtd9_normal_boot_bak.bin` | 262,144 | `6a7785105b00…` | `6a7785105b00…` | `6a7785105b00…` | 全部 | 非活跃槽二级 u-boot（2 月版） |
| `mtd10_kernel_bak.bin` | 4,194,304 | `6849f7c960ef…` | `6849f7c960ef…` | `6849f7c960ef…` | 全部 | 非活跃槽旧版 kernel FIT（约 1.0.8，2023-02-23 前后） |
| `mtd11_rootfs_bak.bin` | 12,582,912 | `5fa3ff1519b4…` | `5fa3ff1519b4…` | `5fa3ff1519b4…` | 全部 | 非活跃槽 1.0.8 rootfs |
| `mtd12_rootfs_data_bak.bin` | 23,068,672 | `6e606b6097c3…` | `4051d4e228cb…` | `46a0cbb5ae0e…` | 否 | 与 mtd7 同一物理区（别名） |
| `mtd13_firmware_bak.bin` | 39,976,960 | `822e486ac84e…` | `d8332f1952d5…` | `80b1a18ab483…` | 否 | 非活跃槽聚合区（写入目标） |
| `mtd14_boot_flag.bin` | 131,072 | `736b1e17d628…` | `4b0bdac350d8…` | `736b1e17d628…` | master=r2 | 前 8 字节 `55AA4246 00000002`（master/r2）或 `…0001`（r1），其余 0xFF |
| `mtd16_ubi0.bin` | 253,952 | `cb3c6859f434…` | `29edba2dcf14…` | `6eb521864610…` | 否 | UBI 卷（config/rootfs_data 的 UBI 元数据） |

## 3. 两个槽的内容

| 槽 | u-boot | 内核 | rootfs | 版本 | 备注 |
|---|---|---|---|---|---|
| 活跃槽（三台） | `f56b29c93db4…`（12 月） | `mtd5` 1.0.12 | `mtd6` 1.0.12 | 1.0.12 / `0x5001000C` / 2023-12-28 | 三台相同 |
| 非活跃槽（三台） | `6a7785105b00…`（2 月） | `mtd10` 1.0.x | `mtd11` 1.0.x（rootfs `build_info.conf`: `BUILD_DATE=230223`、`SYS_SOFTWARE_REVISION=0x50010008`） | 1.0.8 左右 / 2023-02-23 | 三台相同；写入 1.0.12mod/1.0.18 时会覆盖它 |

- 两个 u-boot 解压后 372,268 B，仅版本字符串时间不同（见 `docs/03-boot-chain.md`）。
- `mtd11_rootfs_bak` 是 1.0.8 的 SquashFS（`bytes_used=0xaa77ae`、1390 inodes、mkfs 2023-02-23），
  不是脏数据；它是原厂出厂时的旧备份槽。
- 三台的非活跃槽都保存着旧的 1.0.8，因此“保留原槽回退”中的回退目标是活跃槽 1.0.12，而不是这个旧 1.0.8。

## 4. 聚合分区（mtd8 / mtd13）的内部结构

聚合区从槽起点开始，前 `0x13C0000` 字节就是单槽镜像的有效区：

```
相对偏移      内容
0x000000      槽头 tphdr（0x20000 字节，前 0xd0 为头部字段，其余为填充/保留）
0x020000..0x080000  0xFF 填充（0x60000）
0x080000      kernel 区（0x400000；FIT 后 0xFF 补齐）
0x480000..0x7C0000  0xFF 填充（0x340000）
0x7C0000      rootfs 区（0xC00000；SquashFS 后 0xFF 补齐）
0x13C0000     有效槽镜像结束（物理上对应 rootfs 结束）
```

- 聚合区总长 `0x2620000`，其余部分还包含槽之后的尾部数据（与每台 rootfs_data/UBI 等有关）。
- 对三台备份的验证：`mtd8[0x80000:0x480000] == mtd5`，`mtd8[0x7c0000:0x13c0000] == mtd6`；
  `mtd13[0x80000:0x480000] == mtd10`，`mtd13[0x7c0000:0x13c0000] == mtd11`。
- 槽头 `+0x90`（u-boot md5）与对应槽 u-boot 一致：mtd8 头 = `f56b29c93db4…`（活跃 12 月版，mtd4），
  mtd13 头 = `6a7785105b00…`（非活跃 2 月版，mtd9）。`+0xa0`（payload md5）与对应 kernel+rootfs 一致。
- **槽头模板按设备不同**：
  - master/r2 的 `mtd13` 前 0x20000 字节完全相同（md5 `5d150e2d3656fe4d87c6dbd08468ad0e`）：
    低槽几何（`+0x50=0x00800000`）+ `+0x90=6a778510…`；
  - r1 的 `mtd13` 前 0x20000 字节（md5 `b5b9c751e781e303e1300b3418bef334`）：
    高槽几何（`+0x50=0x04800000`）+ `+0x90=6a778510…`；
  - r1 的 `mtd8` 头则是低槽几何 + `+0x90=f56b…`（活跃槽头），不能拿去构建非活跃槽镜像。

## 5. 逐台唯一数据与恢复警告

**绝不能跨设备混用**：

- `mtd1_factory_info`：设备 MAC、SN、PN、密钥/证书等；写错会导致网络身份/云/校验异常，且丢失后难以恢复。
- `mtd2_art`：无线校准（IPQ5018 + QCN6122 calibration）。写错/丢失会导致无线无校准或功率异常，不可逆（除非有备份）。
- `mtd3_config`、`mtd7_rootfs_data`、`mtd12_rootfs_data_bak`、`mtd16_ubi0`：用户配置/overlay；含 Wi-Fi 配置、密钥、
  持久化脚本等。不是“恢复固件”的一部分，只在整机克隆时需要注意逐台差异。
- `mtd0_factory_boot` 在三台并不全相同（r1 与 master/r2 不同），其内部可能含设备个性化数据；不要拿别的机器的 mtd0 写回。
- 恢复/刷写时按**物理地址/槽位**操作，而不是按备份文件名里的 `mtdX` 编号跨设备照搬；写 NAND 必须使用 `mtd`/`nandwrite`
  或 u-boot `nand write`，禁止 `dd of=/dev/mtd*`。

备份的完整性由每台目录下的 `MANIFEST.md5` 约束；研究中每次构建前都核对了相关分区 md5（mtd4/5/6/9/10/11 三台一致）。

## 6. 未验证/局限

- 没有读取 NAND 物理坏块表/ECC 状态；备份的“全 0xFF”区域按逻辑读出，未做坏块扫描分析。
- `mtd0` 内含多段 ELF/数据，本档案只反汇编了其中的 32 位 U-Boot 段（文件偏移 0x320000 起）；其余段未彻底分析。
- 三台 rootfs_data/UBI 内容含用户配置，本仓库不做解密/公开。
