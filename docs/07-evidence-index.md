# 07 证据索引、校验值、复现命令与未验证项

## 1. 证据等级与来源

| 等级 | 含义 | 本档案中的例子 |
|---|---|---|
| A. 实机只读实测/备份 | 三台设备直接采集或备份文件计算 | `/proc/mtd`、`/proc/cmdline`、device-tree、`iw dev`、各 mtd MD5、`boot_flag` 值 |
| B. 离线反汇编/二进制解析 | 对备份固件做反汇编/结构解析，可复现 | 一级 u-boot 双镜像校验与自动回退逻辑、二级 `bootipq`、FIT 配置、DTB md5、OEM 字段、SquashFS 参数 |
| C. 基于多份备份的强推断 | 没有直接日志但多份数据一致 | `/proc/mtd` 按活跃槽组织分区表（r1 与 master/r2 备份方向相反 + 内核 `Booting from image_1/image_2(partition table)` 字符串） |
| D. 外部资料 | 同型号他人的记录/源码 | HeRockOne 的串口实测（kit/双槽）、TP 头文档；只用于交叉印证 |

关键结论对应的证据：

| 结论 | 证据 |
|---|---|
| 三台为 `WTA301scv1`/硬件 1.1/IPQ5018 + 单 QCN6122 + RTL8367S，运行 1.0.12 `AP-MP03.1` | 三台只读诊断摘要；实机 DT 与 1.0.12 `fdt@mp03.1` 393 项属性一致；ART 只有一份 qcn6122 caldata |
| 1.0.12 与 1.0.18 的 3 个 DTB 逐字节相同 | 从两个 FIT 中提取 FDT 计算 MD5（见 §4） |
| 1.0.10/2.0.2/2.1.2 与 scv1 不匹配 | 三个包的 DTB 是另一组 MD5；2.0.2 MP03.1 的 wifi1 disabled/QCN9000/GPIO27 等与实机冲突 |
| 官方包无法从官方 Web 升级 | `dms` 字符串 + `flash_sign_pk.pem` 解码（RSA-1024）；1.0.18 prodId 与 scv1 不同 |
| 1.0.18 包含 mesh2.0 分支逻辑 | 1.0.18 `bin/dms` 独有字符串；1.0.12 无；插件版本 2022 vs 旧 |
| 一级 u-boot 校验几何 + `+0x90` + `+0xa0`，失败自动回退并改 `boot_flag` | mtd0 偏移 0x320000 的 32 位 ELF 反汇编（函数 0x4a962b80/0x4a962c10/0x4a962e84/0x4a9630e0） |
| 二级 u-boot 只读槽头并 `bootm` kernel，不校验 md5、不读 rootfs | mtd4/mtd9 LZMA 解压（372,268 B，仅版本串 8 字节不同）反汇编（0x4990333c/0x49903410） |
| `+0xa0 = md5(kernel4MiB ‖ rootfs12MiB)` | 三台原厂槽头复算一致；重建的 1.0.12mod/1.0.18 槽头自检一致 |
| r1 高槽镜像必须用 r1 的 mtd13 头（`+0x90=6a77…`） | r1/mater 的 mtd13 头字段与对应槽 u-boot md5；原活跃高槽 mtd8 头为 f56b…（错误来源） |
| 三台 1.0.12 的 kernel/rootfs/u-boot 逐字节一致 | 逐分区 MD5（见 §3 表） |
| 非活跃槽原为 1.0.8（230223） | 解出 `mtd11_rootfs_bak` 的 `etc/build_info.conf`：`BUILD_DATE=230223`、`SYS_SOFTWARE_REVISION=0x50010008` |

## 2. 复现命令

本仓库自带两个工具（只用 Python 3 标准库）：

```bash
# 拆包/查看任意 55AA4C5E 官方包（u-boot、FIT、DTB md5、rootfs 统计）
python3 tools/firmware_inspect.py firmware/WTA301_telecom_v1.1_1.0.18.bin
python3 tools/firmware_inspect.py firmware/wta301e3tymesh3v1_2.0.2.bin --extract /tmp/wta301-2.0.2

# 校验单个槽镜像（对照目标设备 mtd13 的 0x20000 头）
python3 tools/verify_slot_image.py \
  --image   op_single_high_1.0.18_0x4800000.bin \
  --template /path/to/r1_mtd13_header.bin \
  --slot high

# 在仓库根目录校验全部固件（Mac 无 md5sum 时用 shasum -a 256 -c）
sha256sum -c firmware/SHA256SUMS.txt        # 或: shasum -a 256 -c firmware/SHA256SUMS.txt
md5sum -c firmware/MD5SUMS.txt              # 或: md5 -r -c firmware/MD5SUMS.txt
(cd official-mod/tools && shasum -a 256 -c SHA256SUMS.txt)
```

设备侧只读确认（不写 flash）：

```sh
head -c 16 /dev/mtd14 | hexdump -C
# r1: 55 aa 42 46 00 00 00 01；master/r2: 55 aa 42 46 00 00 00 02

dd if=/dev/mtd13 bs=1 count=256 2>/dev/null | hexdump -C
# 目标非活跃槽的槽头：+0x50 几何 +0x90 u-boot md5（三台都应看到 6a77 8510 5b00 d32e bf17 4f09 5ea5 1f32）

dd if=/dev/mtd13 bs=1 count=16 skip=160 2>/dev/null | hexdump -C
# 偏移 0xa0 处是当前非活跃槽 payload md5（写入前可校验模板匹配）
```

提取 FDT 的 MD5 也可用第三方 FDT 工具（`dtc -I dtb`、`fdtget`），或使用本仓库 `tools/firmware_inspect.py` 的输出。

## 3. 校验值总表

### 3.1 原厂固件（仓库内）

| 文件 | 大小 | MD5 | SHA-256 |
|---|---:|---|---|
| `firmware/WTA301_telecom_v1.1_1.0.18.bin` | 17,302,016 | `089f6d2a9ca3eb752274c6af3f469006` | `9d0b56bb716823c419accc051165fd488510e906b60ef1ae1ee4f6e1a0e373bb` |
| `firmware/wta301e3tyv1_1.0.10.bin` | 17,302,016 | `8fd62b68fc0d25d8bfe10d29300bec2f` | `93e2124da51ce9fb71778e3b56c1fcdec03b81c6e9f841b8d54968bcfab49b4c` |
| `firmware/wta301e3tymesh3v1_2.0.2.bin` | 17,302,016 | `412eed6d132639db3f403844c1f53831` | `80f16358051c8262f494d8b1168dfd346432085f32d421e4b3e4507e6909d373` |
| `firmware/wta301shv1_2.1.2_xiaoyi.bin` | 17,302,016 | `01b2ce9ed80c5edfbba7c7a55727c16c` | `e6795a6a6cc6d2e9d7052d7a6e6fd9addc76f25b1ee41d9aafd58c4d8bf6bd85` |
| `firmware/source-archives/WTA301_v1.1_1.0.18.7z` | 14,869,398 | `864790c95fbe3cc584bbd4b6763cd8c9` | `c87caaa0fb80ce432bba5b3b26492ea0eed3e988e8b5a7f4f8e585de471dd0ba` |
| `firmware/source-archives/wta301_v1.1_xiaoyi_2.1.2.rar` | 14,967,861 | `8629bb466069db8423dbb25c3741484f` | `d98289c3ddf8943b17e81cf7f96771c88c5aec257ac147655f5fa37938fcca09` |
| `firmware/scv1-1.0.12-baseline/kernel-1.0.12.fit` | 4,194,304 | `a81120599dc96e4107f0070ee8835207` | `514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e` |
| `firmware/scv1-1.0.12-baseline/rootfs-1.0.12.squashfs` | 12,582,912 | `2c36e5412ed799d9517bdd7c099c0645` | `04db547b64dbdac3dce16378c7e013de87aac41d392d7a30f3b61fcc3100e347` |

### 3.2 官改研究产物（不随仓库分发，校验值备查）

| 产物 | 大小 | MD5 | SHA-256 |
|---|---:|---|---|
| `rootfs_mod.squashfs`（1.0.12mod rootfs） | 11,608,064 | `2a3f0e843fb3348cbe15da04b51f270b` | `c5e13dac7f66af4fff5e0c376be66cc2248a7770c00bc8371d8aad2651565ff8` |
| `op_rootfs_1.0.12mod_0xc00000.bin` | 12,582,912 | `8ceba08060843a633a88795632e3162f` | `6212bb3af700ed54a9b10392e85459c2e0636a352f426407979d053c97557f09` |
| `op_single_high_1.0.12mod_0x4800000.bin`（r1） | 20,709,376 | `9c549b617724fce7c09ed8ad3bb129ff` | `a717e0115117f95a836bbfddc8829c6908f95eb3b8e96599465ba5f6fc870f12` |
| `op_single_low_1.0.12mod_0x800000.bin`（master/r2） | 20,709,376 | `beda4945a946c12b97ce37c6d39d6491` | `a680539df376b9f0c43c0edaf236dc7211ac95ec289d9c4b5f353057840ca179` |
| `op_single_high_1.0.18_0x4800000.bin`（r1） | 20,709,376 | `c8094208375bfacfab286b0dcbc47043` | `e19cea7f6cf98dbc1124f1f8042f97f02efa63547a89a7635e83ae334f3354fa` |
| `op_single_low_1.0.18_0x800000.bin`（master/r2） | 20,709,376 | `affec9f9d375040340d3fc4b86ee663a` | `554af5dd6b70a1948e9e880c001f5e6ddf0b98320090866410255759436911b9` |
| `op_tphdr_high_1.0.18_0x20000.bin`（r1 mtd13 头，改 +0xa0） | 131,072 | `fae7899e06ec745bcb498aa35e60d74b` | `6fdc2f704faa295fad321df996e6414d265d3388f91d303f3c39647e94e27dc6` |
| `op_tphdr_high_0x20000.bin`（r1 mtd13 头，1.0.12mod，改 +0xa0） | 131,072 | `b596620a70790b89e5a9d8ada89632d4` | `5b74647964905eb7754f74e680b366affdb8e4e3c0338938fef54a2cce828fb5` |

> 说明：这些官改成品不在本仓库（含测试口令哈希），只列哈希以核对私有存储中的文件；
> 若用 `verify_slot_image.py` 校验，请以本机模板和实际文件重新计算为准。

### 3.3 三台备份分区 MD5（脱敏前缀见 `docs/05-stock-backups.md`）

公共分区（三台逐字节相同）：

```
mtd4_normal_boot.bin      f56b29c93db4192e44c7f0fc462fca5c
mtd5_kernel.bin           a81120599dc96e4107f0070ee8835207
mtd6_rootfs.bin           2c36e5412ed799d9517bdd7c099c0645
mtd9_normal_boot_bak.bin  6a7785105b00d32ebf174f095ea51f32
mtd10_kernel_bak.bin      6849f7c960ef3b15dfd4c467e6b7edb1
mtd11_rootfs_bak.bin      5fa3ff1519b4a87da3ce659cef0328e7
```

其他分区（每台不同或部分相同）前缀见 `docs/05-stock-backups.md` §2。

## 4. 原始材料清单（研究环境/私有存储）

| 材料 | 位置（私有） | 用途 |
|---|---|---|
| 三台全分区备份（mtd0–mtd14, mtd16） | 本地 `wta301-backup` 与 OpenList 私有备份 | 硬件/启动/官改分析的基础；**不公开** |
| 三台只读诊断包（含 device-tree.tar.gz） | 本地 `onddevice-review` / OpenList 私有 | 实机硬件事实；`05-wireless.txt` 含敏感信息，不公开 |
| mtd0 反汇编（factory_boot 32 位 ELF） | 本地 `official-mod/uboot-analysis/factory_boot_32.asm` | 一级 u-boot 逻辑证据 |
| mtd4/mtd9 解压反汇编 | 本地 `official-mod/uboot-analysis/normal_boot_high.asm` | 二级 bootipq 证据 |
| 旧 ImmortalWrt 仓库与离线包 | git `archive/immortalwrt-build` 分支 / 本地旧 repo / OpenList 旧目录 | 仅归档；已作废 |
| rootfs_mod 与官改单镜像 | 本地 `official-mod/out*` / OpenList 私有 | 含测试口令哈希，不公开 |

## 5. 未验证项 / 开放问题

1. **没有在任一真机上执行过刷写**：1.0.12mod、1.0.18 槽镜像、无 TTL 流程均未上机验证。
2. `mtd` 工具只在离线做了动态符号与依赖检查，未在设备的 armel musl 环境实际运行。
3. 1.0.18 在 scv1 上的用户态：OEM `WTA301v1` vs `WTA301scv1`、旧 overlay 兼容、默认 IP/云/Mesh、
   Wi-Fi/NSS 吞吐与稳定性、Mesh 2.0 与 1.0.12 节点混用等，全部未知。
4. 一级 u-boot 自动回退逻辑由反汇编确认；本档案没有在三台设备上故意制造校验失败来实测回退（但外部同型号记录有
   `Image_1 check failed, to check image_2 now` 类日志）。
5. 2.0.x 适配版未构建：FIT `fdt@mp03.1` 替换 + 重算 hash 未做。
6. 1.0.18 rootfs 未精简/重打包（超出 12 MiB 槽），未加 dropbear。
7. `docs/03-boot-chain.md` 中 `+0x5c` 长度的 1 MiB 上取整行为来自指令位运算推演；其实际读入长度仅影响多读填充区，不影响 FIT。
8. 硬件物理层面：4 LAN+1 WAN 逐口对应与千兆/2.5G 实际协商、按键/LED 的物理行为、NAND 坏块与 ECC 状态未逐项验证。

## 6. 版本与更新记录

- 2026-12-25：三台只读调查；原厂包拆包/DTB/OEM/官方 Web 校验分析；启动链逆向；1.0.18 兼容与 Mesh 2.0 证据；
  1.0.12mod / 1.0.18 槽镜像构建（高槽头由 f56b 修正为 r1 自己的 mtd13 头 6a77）；无 TTL 方案与工具准备。
- 2026-12-25（本次仓库转换）：ImmortalWrt 编译路线作废（tag/branch 归档）；本仓库改为原厂固件与详细研究档案；
  上传用户提供的原厂固件与 1.0.12 基线；整理全部文档。
