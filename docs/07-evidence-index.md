# 07 证据索引、校验值、复现命令与未验证项

## 1. 证据等级

| 等级 | 含义 | 例子 |
|---|---|---|
| A 实机只读/备份 | 设备直接采集或备份文件计算 | `/proc/mtd`、`/proc/cmdline`、DT、`iw dev`、分区 MD5、`boot_flag` |
| B 离线反汇编/解析 | 对备份固件反汇编或解析结构 | 一级/二级 u-boot 逻辑、FIT/DTB/OEM 字段、SquashFS 参数 |
| C 多份备份强推断 | 无直接日志但多份数据一致 | `/proc/mtd` 按活跃槽摆放（r1 与 master/r2 方向相反 + 内核字符串） |
| D 外部资料 | 同型号他人记录/源码 | HeRockOne 串口实测、TP 头文档（仅交叉印证） |

关键结论及证据（逐条）：

- 三台为 `WTA301scv1`/硬件 1.1/IPQ5018+单 QCN6122+RTL8367S，运行 1.0.12 `AP-MP03.1`：三台只读诊断；
  实机 DT 与 1.0.12 `fdt@mp03.1` 393 项属性一致；ART 无第二份 caldata。
- 1.0.18 的 3 个 DTB 与 1.0.12 逐字节相同：从两边 FIT 提取 FDT 计算 md5（§4）。
- 1.0.10/2.0.2/2.1.2 与 scv1 不匹配：DTB 为 B 组；2.0.2 MP03.1 的 wifi1 disabled/QCN9000/GPIO27 等与实机冲突。
- 官方 Web 升级会拒绝这些包/自编包：`dms` 字符串 + `flash_sign_pk.pem`（RSA-1024）+ prodId 不同。
- 1.0.18 有 mesh2.0 分支逻辑：1.0.18 `bin/dms` 独有字符串；1.0.12 无；插件 2022 vs 旧。
- 一级 u-boot 校验几何 + `+0x90` + `+0xa0`，失败自动回退并改 flag：mtd0 0x320000 的 32 位 ELF 反汇编
  （0x4a962b80/2c10/2e84/30e0）。
- 二级 u-boot 只读槽头并 bootm，不校验 md5、不读 rootfs：mtd4/mtd9 解压 372,268 B（仅版本串不同）反汇编
  （0x4990333c/3410）。
- `+0xa0 = md5(kernel4MiB ‖ rootfs12MiB)`：三台原厂槽头复算一致；重建槽头自检一致。
- r1 高槽镜像必须用 r1 mtd13 头（`+0x90=6a77…`）：各台 mtd13 头字段与 u-boot md5；master 活跃高槽 mtd8 头为 f56b…。
- 三台 1.0.12 kernel/rootfs/u-boot 逐字节一致：共享分区 MD5 表。
- 非活跃槽原为 1.0.8（230223）：解出 `mtd11_rootfs_bak` 的 `etc/build_info.conf`：
  `BUILD_DATE=230223`、`SYS_SOFTWARE_REVISION=0x50010008`。

## 2. 复现命令

```bash
# 官方容器分析/拆包（只用 Python 3 标准库）
python3 tools/firmware_inspect.py firmware/WTA301_telecom_v1.1_1.0.18.bin
python3 tools/firmware_inspect.py firmware/wta301e3tymesh3v1_2.0.2.bin --extract /tmp/wta301-2.0.2

# 槽镜像校验（对照目标设备 mtd13 前 0x20000）
python3 tools/verify_slot_image.py \
  --image op_single_high_1.0.18_0x4800000.bin \
  --template r1_mtd13_header.bin --slot high

# 校验固件（在仓库根目录）
sha256sum -c firmware/SHA256SUMS.txt        # macOS 可用 shasum -a 256 -c
md5sum -c firmware/MD5SUMS.txt              # macOS 可用 md5 -r -c
(cd official-mod/tools && shasum -a 256 -c SHA256SUMS.txt)
```

设备侧只读核对（不写 flash）：

```sh
head -c 16 /dev/mtd14 | hexdump -C
# r1: 55 aa 42 46 00 00 00 01；master/r2: 55 aa 42 46 00 00 00 02

dd if=/dev/mtd13 bs=1 count=256 2>/dev/null | hexdump -C
# +0x50 几何：r1=04 80 00 00（0x4800000）；master/r2=00 80 00 00（0x800000）
# +0x90 三台均应为：6a 77 85 10 5b 00 d3 2e bf 17 4f 09 5e a5 1f 32
```

## 3. 校验值

### 3.1 原厂固件（仓库内）

```text
MD5:
089f6d2a9ca3eb752274c6af3f469006  firmware/WTA301_telecom_v1.1_1.0.18.bin
8fd62b68fc0d25d8bfe10d29300bec2f  firmware/wta301e3tyv1_1.0.10.bin
412eed6d132639db3f403844c1f53831  firmware/wta301e3tymesh3v1_2.0.2.bin
01b2ce9ed80c5edfbba7c7a55727c16c  firmware/wta301shv1_2.1.2_xiaoyi.bin
a81120599dc96e4107f0070ee8835207  firmware/scv1-1.0.12-baseline/kernel-1.0.12.fit
2c36e5412ed799d9517bdd7c099c0645  firmware/scv1-1.0.12-baseline/rootfs-1.0.12.squashfs

SHA-256:
9d0b56bb716823c419accc051165fd488510e906b60ef1ae1ee4f6e1a0e373bb  firmware/WTA301_telecom_v1.1_1.0.18.bin
93e2124da51ce9fb71778e3b56c1fcdec03b81c6e9f841b8d54968bcfab49b4c  firmware/wta301e3tyv1_1.0.10.bin
80f16358051c8262f494d8b1168dfd346432085f32d421e4b3e4507e6909d373  firmware/wta301e3tymesh3v1_2.0.2.bin
e6795a6a6cc6d2e9d7052d7a6e6fd9addc76f25b1ee41d9aafd58c4d8bf6bd85  firmware/wta301shv1_2.1.2_xiaoyi.bin
514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e  firmware/scv1-1.0.12-baseline/kernel-1.0.12.fit
04db547b64dbdac3dce16378c7e013de87aac41d392d7a30f3b61fcc3100e347  firmware/scv1-1.0.12-baseline/rootfs-1.0.12.squashfs
```

### 3.2 官改研究产物（不随仓库分发，哈希备查）

```text
rootfs_mod.squashfs（1.0.12mod rootfs）
  md5    2a3f0e843fb3348cbe15da04b51f270b
  sha256 c5e13dac7f66af4fff5e0c376be66cc2248a7770c00bc8371d8aad2651565ff8
op_rootfs_1.0.12mod_0xc00000.bin
  md5    8ceba08060843a633a88795632e3162f
  sha256 6212bb3af700ed54a9b10392e85459c2e0636a352f426407979d053c97557f09
op_single_high_1.0.12mod_0x4800000.bin（r1）
  md5    9c549b617724fce7c09ed8ad3bb129ff
  sha256 a717e0115117f95a836bbfddc8829c6908f95eb3b8e96599465ba5f6fc870f12
op_single_low_1.0.12mod_0x800000.bin（master/r2）
  md5    beda4945a946c12b97ce37c6d39d6491
  sha256 a680539df376b9f0c43c0edaf236dc7211ac95ec289d9c4b5f353057840ca179
op_single_high_1.0.18_0x4800000.bin（r1）
  md5    c8094208375bfacfab286b0dcbc47043
  sha256 e19cea7f6cf98dbc1124f1f8042f97f02efa63547a89a7635e83ae334f3354fa
op_single_low_1.0.18_0x800000.bin（master/r2）
  md5    affec9f9d375040340d3fc4b86ee663a
  sha256 554af5dd6b70a1948e9e880c001f5e6ddf0b98320090866410255759436911b9
op_tphdr_high_1.0.18_0x20000.bin（r1 mtd13 头，改 +0xa0）
  md5    fae7899e06ec745bcb498aa35e60d74b
  sha256 6fdc2f704faa295fad321df996e6414d265d3388f91d303f3c39647e94e27dc6
op_tphdr_high_0x20000.bin（r1 mtd13 头，1.0.12mod，改 +0xa0）
  md5    b596620a70790b89e5a9d8ada89632d4
  sha256 5b74647964905eb7754f74e680b366affdb8e4e3c0338938fef54a2cce828fb5
```

### 3.3 共享备份分区（三台一致）

```text
mtd4_normal_boot.bin      f56b29c93db4192e44c7f0fc462fca5c
mtd5_kernel.bin           a81120599dc96e4107f0070ee8835207
mtd6_rootfs.bin           2c36e5412ed799d9517bdd7c099c0645
mtd9_normal_boot_bak.bin  6a7785105b00d32ebf174f095ea51f32
mtd10_kernel_bak.bin      6849f7c960ef3b15dfd4c467e6b7edb1
mtd11_rootfs_bak.bin      5fa3ff1519b4a87da3ce659cef0328e7
```

## 4. DTB / FIT 复算要点

```text
FIT 三配置：config@mp03.3 / config@mp03.1 / config@mp02.1，default=config@mp02.1
实机运行：config@mp03.1

fdt md5：
MP03.3（所有版本相同）  2b963921f0630a2363a4b12d054e4a81
A 组（1.0.12/1.0.18）MP03.1  41c65dea7125798c3ad273f2d1136e41
A 组 MP02.1              3dfa08fa59137b3b2ffd00561895dbf1
B 组（1.0.10/2.0.2/2.1.2）MP03.1  7b5f60d9818c248995c55ac33bf44f85
B 组 MP02.1              a82f281822e4ddd9f808e967e9bb0e04
```

## 5. 原始材料索引（私有，不公开分发）

| 材料 | 内容 |
|---|---|
| 三台全分区备份（mtd0–mtd14、mtd16） | 硬件/启动/官改分析基础；含逐台唯一数据 |
| 三台只读诊断包（含 device-tree.tar.gz） | 实机硬件事实；`05-wireless.txt` 含敏感信息 |
| mtd0 反汇编（`factory_boot_32.asm`） | 一级 u-boot 逻辑证据 |
| mtd4/mtd9 解压反汇编（`normal_boot_high.asm`） | 二级 `bootipq` 证据 |
| 旧 ImmortalWrt 仓库/离线包 | 归档分支 `archive/immortalwrt-build` 与旧存储 |
| `rootfs_mod` 与官改单镜像 | 含测试口令哈希，只留私有存储 |

## 6. 未验证项 / 开放问题

1. **没有在任一真机上执行过刷写**：1.0.12mod、1.0.18 槽镜像、无 TTL 流程均未上机。
2. `mtd` 工具只做过离线依赖/符号检查，未在设备的 armel musl 环境实际运行。
3. 1.0.18 在 scv1 上的用户态、OEM 不匹配、旧 overlay、默认 IP/云/Mesh、Wi-Fi/NSS 吞吐/稳定性、
   Mesh 2.0 与 1.0.12 节点混用均未知。
4. 一级自动回退由反汇编确认，未在三台设备上故意制造校验失败实测；外部同型号记录有回退日志。
5. 2.0.x 适配版未构建（FIT `fdt@mp03.1` 替换 + hash 重算未做）。
6. 1.0.18 rootfs 未瘦身/重打包，无 dropbear。
7. `+0x5c` 长度的 1 MiB 向上取整行为来自位运算推演；只影响多读填充区，不影响 FIT 解析。
8. 硬件物理层面：4 LAN+1 WAN 逐口对应与协商速率、按键/LED 物理行为、NAND 坏块/ECC 状态未逐项验证。

## 7. 更新记录

- 2026-12-25：三台只读调查；原厂包拆包/OEM/DTB/Web 校验分析；启动链逆向；1.0.18 兼容与 Mesh 2.0 证据；
  1.0.12mod / 1.0.18 槽镜像构建（高槽头由 f56b 修正为 r1 mtd13 的 6a77）；无 TTL 方案与工具准备。
- 2026-12-25：ImmortalWrt 编译路线作废（分支/标签归档）；仓库转为原厂固件与研究档案；上传 4 个原厂包与 1.0.12 基线；
  **只保留 4 个官方 `.bin`（不含重复压缩档）；全部文档重整（表格收窄、哈希/长清单改用代码块）并扩充附录、FAQ 与检查清单**。
