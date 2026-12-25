# 05 三台设备全分区备份与逐分区分析

2026-12-23 对三台 `WTA301scv1` 做了全分区只读备份；2026-12-25 做了实机只读调查与核对。
**备份原始数据不在本公开仓库**：`mtd1 factory_info`、`mtd2 art`、`mtd3 config`、`mtd7 rootfs_data` 等
包含逐台唯一的 MAC/SN/密钥/无线校准/用户配置与 Wi-Fi 凭据，只保存在私有研究环境与用户私有存储。
公开文档不写完整 MAC/SN、口令或校准内容。

角色：`master`（主节点，flag `02`）、`r1`（RE 1，flag `01`）、`r2`（RE 2，flag `02`）。

## 1. 备份文件构成

每台目录包含：

```text
mtd0_factory_boot.bin       mtd8_firmware.bin
mtd1_factory_info.bin       mtd9_normal_boot_bak.bin
mtd2_art.bin                mtd10_kernel_bak.bin
mtd3_config.bin             mtd11_rootfs_bak.bin
mtd4_normal_boot.bin        mtd12_rootfs_data_bak.bin
mtd5_kernel.bin             mtd13_firmware_bak.bin
mtd6_rootfs.bin             mtd14_boot_flag.bin
mtd7_rootfs_data.bin        mtd16_ubi0.bin
MANIFEST.md5 / DEVICE-INFO.txt
```

> 备份文件名用的是 `/proc/mtd` 的**逻辑编号**，而 `/proc/mtd` 是按当前活跃槽摆放的（见 `01-hardware.md` §5.3），
> 所以同名文件在三台对应的物理槽可能不同；判断低/高槽必须结合 `boot_flag` 与槽头几何。

## 2. 分区总表

| 文件 | 大小 | 跨设备 | 说明 |
|---|---|---|---|
| `mtd0_factory_boot.bin` | 3,932,160 | master=r2 | 一级引导（含双镜像校验 + Web failsafe） |
| `mtd1_factory_info.bin` | 131,072 | 各不同 | 逐台唯一：MAC/SN/PN/密钥等 |
| `mtd2_art.bin` | 131,072 | 各不同 | 逐台唯一：Wi-Fi 校准/ART |
| `mtd3_config.bin` | 2,097,152 | 各不同 | 配置 UBI（`ubi.mtd=3`） |
| `mtd4_normal_boot.bin` | 262,144 | 全部相同 | 活跃槽二级 u-boot（12 月版） |
| `mtd5_kernel.bin` | 4,194,304 | 全部相同 | 活跃槽 1.0.12 kernel FIT |
| `mtd6_rootfs.bin` | 12,582,912 | 全部相同 | 活跃槽 1.0.12 rootfs |
| `mtd7_rootfs_data.bin` | 23,068,672 | 各不同 | 共享 overlay（UBI） |
| `mtd8_firmware.bin` | 39,976,960 | 各不同 | 活跃槽聚合区 |
| `mtd9_normal_boot_bak.bin` | 262,144 | 全部相同 | 非活跃槽二级 u-boot（2 月版） |
| `mtd10_kernel_bak.bin` | 4,194,304 | 全部相同 | 非活跃槽旧版 kernel（约 1.0.8） |
| `mtd11_rootfs_bak.bin` | 12,582,912 | 全部相同 | 非活跃槽旧版 rootfs（1.0.8，230223） |
| `mtd12_rootfs_data_bak.bin` | 23,068,672 | 各不同 | 与 mtd7 同物理区（别名） |
| `mtd13_firmware_bak.bin` | 39,976,960 | 各不同 | 非活跃槽聚合区（写入目标） |
| `mtd14_boot_flag.bin` | 131,072 | master=r2 | 前 8 字节 `55AA4246 0000000{1,2}` + 0xFF |
| `mtd16_ubi0.bin` | 253,952 | 各不同 | UBI 卷元数据/内容 |

## 3. 共享分区 MD5（三台逐字节相同）

```text
mtd4_normal_boot.bin      f56b29c93db4192e44c7f0fc462fca5c
mtd5_kernel.bin           a81120599dc96e4107f0070ee8835207
mtd6_rootfs.bin           2c36e5412ed799d9517bdd7c099c0645
mtd9_normal_boot_bak.bin  6a7785105b00d32ebf174f095ea51f32
mtd10_kernel_bak.bin      6849f7c960ef3b15dfd4c467e6b7edb1
mtd11_rootfs_bak.bin      5fa3ff1519b4a87da3ce659cef0328e7
```

逐台唯一或部分相同的分区 MD5 前缀：

```text
文件                       master             r1                 r2
mtd0_factory_boot          c9b4bcfcddc0…      72c4bcccf39c…      c9b4bcfcddc0…
mtd1_factory_info          703a7708e1d8…      f45727b4b3e0…      b56c6923af15…
mtd2_art                   6e01e352a90c…      6ceb7e57b26f…      01202c3c47a7…
mtd3_config                e092ec7094d7…      322121f22854…      6b0af97078e3…
mtd7_rootfs_data           20d3f3f7c32a…      4654396b66de…      eeeb406f229d…
mtd8_firmware              36c10cf58f11…      faf6a367d72f…      e1b2c66f5ea2…
mtd12_rootfs_data_bak      6e606b6097c3…      4051d4e228cb…      46a0cbb5ae0e…
mtd13_firmware_bak         822e486ac84e…      d8332f1952d5…      80b1a18ab483…
mtd14_boot_flag            736b1e17d628…      4b0bdac350d8…      736b1e17d628…
mtd16_ubi0                 cb3c6859f434…      29edba2dcf14…      6eb521864610…
```

## 4. 两个槽的内容

| 项 | 活跃槽（三台相同） | 非活跃槽（三台相同） |
|---|---|---|
| 二级 u-boot | `f56b29c9…`（Dec 2023） | `6a778510…`（Feb 2023） |
| 内核 | 1.0.12（mtd5，FIT 0x27a034） | 旧版约 1.0.8（mtd10） |
| rootfs | 1.0.12（mtd6，used 0xaadfda） | 1.0.8（mtd11，used 0xaa77ae） |

- 非活跃槽 rootfs 的 `build_info.conf`：`BUILD_DATE=230223`、`SYS_SOFTWARE_REVISION=0x50010008`。
- 两个版本的 u-boot 解压后 372,268 B，仅编译时间 8 字节不同（见 `03-boot-chain.md`）。
- 非活跃槽不是垃圾数据，是出厂时的旧版本 1.0.8 备份槽；写入 1.0.12mod/1.0.18 会覆盖它。
- 三台的非活跃槽 u-boot 都是 2 月版 6a77；活跃槽 u-boot 都是 12 月版 f56b。

## 5. 聚合分区（mtd8 / mtd13）内部结构

前 `0x13C0000` 字节是有效槽镜像区：

```text
相对偏移     长度       内容
0x000000     0x020000   槽头 tphdr（前 0xd0 为字段，剩余保留/填充）
0x020000     0x060000   0xFF 填充
0x080000     0x400000   kernel 区（FIT 后补 0xFF）
0x480000     0x340000   0xFF 填充
0x7C0000     0xC00000   rootfs 区（SquashFS 后补 0xFF）
0x13C0000    …          槽镜像结束；mtd8/mtd13 总长仍为 0x2620000
```

校验关系（三台均成立）：

```text
mtd8[0x80000:0x480000]  == mtd5      mtd8[0x7c0000:0x13c0000] == mtd6
mtd13[0x80000:0x480000] == mtd10     mtd13[0x7c0000:0x13c0000] == mtd11
mtd8  头 +0x90 = f56b… (mtd4)       头 +0xa0 = md5(mtd5 ‖ mtd6)
mtd13 头 +0x90 = 6a77… (mtd9)       头 +0xa0 = md5(mtd10 ‖ mtd11)
```

槽头模板（每台非活跃槽 `/dev/mtd13` 的前 0x20000）：

| 设备 | mtd13 头 md5 | 几何 | `+0x90` |
|---|---|---|---|
| r1 | `b5b9c751e781e303e1300b3418bef334` | 高槽 `0x4800000` | `6a778510…` |
| master / r2 | `5d150e2d3656fe4d87c6dbd08468ad0e` | 低槽 `0x800000` | `6a778510…` |

- master 与 r2 的 mtd13 前 0x20000 字节完全一致；r1 的 mtd13 是“高槽几何 + 6a77”。
- r1 的 mtd8 头是“低槽几何 + f56b”（活跃槽头），不能拿来构建 r1 非活跃高槽镜像。
- `+0xc0` 机型串后一字节：活跃槽头为 `02`，非活跃槽头为 `00`；其余字段保持模板原值。

## 6. 逐台唯一数据与恢复警告

- **`mtd1_factory_info`**：设备 MAC、SN、PN、密钥/证书等；写错会导致身份/云/校验异常，丢失难恢复。
- **`mtd2_art`**：Wi-Fi 校准（IPQ5018 @偏移 0x1000、QCN6122_1 @157696；第二颗 @311296 全 0）。
  丢/写错会导致无线无校准，不可逆（除非有备份）。三台 ART 各不同，严禁跨机混用或用 r1 的 ART 生成给另两台。
- **`mtd3_config`、`mtd7_rootfs_data`、`mtd12_rootfs_data_bak`、`mtd16_ubi0`**：用户配置/overlay，含 Wi-Fi 配置与
  持久化脚本；不是固件镜像的一部分，整机克隆时需逐台保留。
- **`mtd0_factory_boot`**：三台并非全同（r1 与 master/r2 不同），可能含设备个性化数据，不能跨机写回。
- **恢复/刷写**：按物理偏移/槽头判断，不要按备份文件名里的 `mtdX` 编号照搬到另一台；用 `mtd`/`nandwrite`/u-boot
  `nand write`，禁止 `dd of=/dev/mtd*`。
- 备份完整性由每台 `MANIFEST.md5` 约束；研究中构建前都核对过 mtd4/5/6/9/10/11 的 md5（三台一致）。

## 7. ART 与 factory_info（脱敏说明）

- **mtd2 ART**（128 KiB）：r1 的 mtd2 解包后得到 512 KiB 的 `virtual_art.bin`（通过 `gzip → tar` 读取）。
  校准数据布局与实机单 QCN6122 一致：
  - IPQ5018 的 caldata 位于偏移 `0x1000`（有数据）；
  - QCN6122_1 的 caldata 位于偏移 `157696`（0x26800，有数据）；
  - QCN6122_2 的 caldata 位于偏移 `311296`（0x4C000，全 0，无第二颗芯片）。
  三台 ART 各自独立，含各自校准值，不能互刷。`factory_info`（mtd1）结构与设备 MAC/SN/PN/证书/私钥相关，
  不在公开文档展开内容；只需知道它与 mtd2 一样是逐台唯一、必须原样保留。
- **BDF 与 ART 的关系**：rootfs 只带板级 BDF 模板；运行期 `read_caldata_to_fs.sh`/无线驱动按 DTB 的
  `qcom,bdf-addr` 等从本机 ART 读取校准。刷改 rootfs 不会改 ART；做 OpenWrt 等其他系统时需按本机 ART 重新生成
  BDF（旧 ImmortalWrt 路线因 BDF/驱动不匹配而报废，见 `06-immortalwrt-postmortem.md`）。

## 8. 未验证 / 局限

- 未读取 NAND 物理坏块表/ECC 状态；未分析 `mtd0` 中除 32 位 U-Boot 段以外的其他 ELF/数据段。
- `mtd7` rootfs_data 的 UBI 内容含用户配置，未在公开文档中解密/展开。
- 未把三台完整备份打成公开压缩包；原始备份只在私有存储中。
- ART/ factory_info 的字段语义只做了必要识别，未逐一逆向其二进制格式。
