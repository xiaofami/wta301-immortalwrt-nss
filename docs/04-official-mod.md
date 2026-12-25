# 04 官方固件基础修改（官改）研究

本文记录在 `WTA301scv1`（三台，原厂 1.0.12）上做“官方固件基础修改（官改）”的路线、已完成的离线构建、
槽镜像构造、无 TTL / TTL 刷写方案、校验与风险。

**范围说明**：全部为离线研究与文件准备，**没有把任何官改/自编镜像写入实机**。所有刷写步骤都是供后续真机验证的操作说明。

---

## 1. 为什么转向官改

原厂 4.4.60 + QSDK 固件已经带完整可用的 NSS 栈：`qca-nss-drv`、`qca-nss-ecm`、`qca-nss-dp`、`qca-ssdk`、
`rtl8367sc_gsw`（RTL8367S family C）与 `qca-nss0-retail.bin`；2.4G/5G 驱动、校准、Mesh 组件都在。
而 ImmortalWrt 6.12 回移版缺少 Wi-Fi NSS offload 与 RTL8367S 交换口 offload 的补丁（详见
`docs/06-immortalwrt-postmortem.md`），继续走 OpenWrt 路线实际得不到 NSS 收益。

官改路线由此确定：**保留原厂内核 FIT、DTB、一级/二级 u-boot、NSS/ECM/交换驱动与全部固件 blob，只改 SquashFS rootfs**。
这同时绕开了外部 DTB/驱动不匹配的风险，但无法改变内核或新增需要内核模块的功能。

## 2. 原厂系统的约束

| 项目 | 事实 | 对官改的影响 |
|---|---|---|
| 用户态 ABI | 32 位 ARM EABI5 **soft-float（armel）**，musl **1.1.16**，busybox 1.19.4 | 不能用 armhf/aarch64 包；可用 LEDE 17.01.7 `arm_arm926ej-s`（同为 musl 1.1.16）或静态 armel 程序 |
| init/配置 | `/etc/rc.common` + `/etc/rc.d/S*`；无 procd/uci | init 脚本不能依赖 procd/uci，不能执行 OpenWrt ipk 的 postinst |
| 内核 | 4.4.60 厂商内核，35 个模块；NSS/交换机/无线模块配套 | 不要改 kernel/DTB/模块；改 rootfs 不影响原厂 NSS |
| rootfs 文件系统 | SquashFS 4.0 / xz / 256 KiB block | 重打包需保持兼容参数并 ≤ `0xC00000`（12 MiB） |
| 槽几何 | 低槽：u-boot 0x700000 / tphdr 0x800000 / kernel 0x880000 / rootfs 0xFC0000；高槽：0x4700000 / 0x4800000 / 0x4880000 / 0x4FC0000 | 高/低槽头不可混用；目标头必须来自目标非活跃槽 |
| 槽头校验 | 一级 u-boot 校验几何、`+0x90`（u-boot md5）、`+0xa0`（kernel+rootfs md5）；槽级无 RSA | 不换 u-boot 时只重算 `+0xa0`；`+0x90` 用目标槽自己的值 |
| 启动选槽 | `boot_flag` 第 8 字节：`01` 低槽优先，`02` 高槽优先；首选槽校验失败且另一槽通过则自动改写 `boot_flag` 回退 | 只写非活跃槽再切 `boot_flag`；保留活跃槽作回退 |
| 官方 Web 升级 | dms 校验 productId/PN/HwID + TP RSA-1024 签名 | 自编/官改包无法走官方 Web；只能已 root 的 `mtd` 或 TTL u-boot |
| 根分区与 overlay | rootfs `mtdblock6`（SquashFS）；overlay 为 mtd7 的 UBI 卷（`ubi.mtd=7`），config 为 mtd3（`ubi.mtd=3`）；内核 cmdline 固定 | rootfs 改后无需动 cmdline；清理/保留 overlay 会影响登录与配置 |

## 3. 基线选择

三台共同的 1.0.12 scv1：

- kernel：`mtd5_kernel.bin`（4 MiB，md5 `a81120599dc96e4107f0070ee8835207`，FIT totalsize `0x27a034`，三台逐字节相同）；
- rootfs：`mtd6_rootfs.bin`（12 MiB，md5 `2c36e5412ed799d9517bdd7c099c0645`，SquashFS 4.0/xz/256K，
  `bytes_used=0xaadfda`，1390 inodes，三台逐字节相同）；
- 1.0.12 的 u-boot/槽头与 NSS 固件等三台也一致（u-boot 与头字段除外）。

选它而不是 1.0.18 作为基线的原因：1.0.12 是三台运行中、与硬件/驱动/ART 完全配套的 scv1 原厂版本；
1.0.18 是 `WTA301v1` 另一 OEM 分支且构建日期更早，适合作为第二阶段实验。

## 4. 阶段 1：1.0.12 最小官改验证版（1.0.12mod）

目的：验证“修改 rootfs → 重打包 SquashFS → 重算槽头 → 写非活跃槽 → 切 `boot_flag`”全链路，
同时尽量不改动原厂网络/无线/NSS 行为。

### 4.1 改动清单（全部在 rootfs 内）

1. 合入 `dropbear 2017.75-5`（LEDE 17.01.7 `arm_arm926ej-s`，musl 1.1.16）到 `/usr/sbin/dropbear`，
   创建 `/usr/bin/{ssh,scp,dbclient,dropbearkey}` 符号链接；依赖 `libc.so`、`libgcc_s.so.1`（原厂 rootfs 都有）。
2. 新增 `/etc/init.d/dropbear`（不依赖 procd/uci；`dropbear -R -p 22`，首次启动自动生成 host key 到 overlay）
   并创建 `/etc/rc.d/S51dropbear`。
3. `/etc/profile` 去掉最后一行 `/sbin/psh`，登录后进入正常 shell（ash）。
4. `/etc/shadow` 的 root 密码哈希改为与三台原有持久化方案一致的测试口令（**公开文档不展示口令或哈希**；
   原厂 rootfs 与官改镜像里的该字段属于实验室测试凭据，建议真机使用后立即改密）。
5. 新增 `/etc/wta301-mod-release` 标记文件。其余原厂脚本、云/Mesh/e-Link、无线、NSS 栈不动。

### 4.2 离线构建与校验

构建脚本：`official-mod/scripts/build_slot.py`（输入 mtd5 kernel、生成的 `rootfs_mod.squashfs`、
r1 的 mtd13 头，输出槽镜像与分件；脚本中路径为研究环境绝对路径，移植时需调整）。

| 产物 | 大小 | MD5 | SHA-256 |
|---|---|---|---|
| `rootfs_mod.squashfs`（SquashFS 4.0/xz/256K） | 11,608,064 B（used `0xb11c74`，余量 974,848 B） | `2a3f0e843fb3348cbe15da04b51f270b` | `c5e13dac7f66af4fff5e0c376be66cc2248a7770c00bc8371d8aad2651565ff8` |
| `op_rootfs_1.0.12mod_0xc00000.bin`（尾部 0xFF 补齐） | 12,582,912 B | `8ceba08060843a633a88795632e3162f` | `6212bb3af700ed54a9b10392e85459c2e0636a352f426407979d053c97557f09` |
| `op_kernel_1.0.12_0x400000.bin`（原厂 1.0.12 FIT 未改） | 4,194,304 B | `a81120599dc96e4107f0070ee8835207` | `514bd40bf80d39cb646c659d7be4935f457ca0f9f351ff63ee4036197fe7cc5e` |
| `op_single_high_1.0.12mod_0x4800000.bin`（r1 高槽） | 20,709,376 B | `9c549b617724fce7c09ed8ad3bb129ff` | `a717e0115117f95a836bbfddc8829c6908f95eb3b8e96599465ba5f6fc870f12` |
| `op_single_low_1.0.12mod_0x800000.bin`（master/r2 低槽） | 20,709,376 B | `beda4945a946c12b97ce37c6d39d6491` | `a680539df376b9f0c43c0edaf236dc7211ac95ec289d9c4b5f353057840ca179` |

- 1.0.12mod 的槽头：`+0x90` 保持目标非活跃槽原有 u-boot md5 `6a778510…`；`+0xa0` 已按 kernel 4 MiB + rootfs 12 MiB 重算。
- 两个单镜像与目标槽头模板逐字节比较：仅 `0xa0..0xaf` 16 字节不同；`rootfs_mod` 可被 `unsquashfs` 正常解开，
  `/var -> /tmp`、dropbear、rc 链接、profile、shadow 修改均在。
- 说明：`op_single_high_1.0.12mod_0x4800000.bin` 已按 r1 的 `mtd13` 头重建（旧版误用 master 活跃高槽头 `f56b…` 的 SHA-256
  `c3236571…` 已作废）。

## 5. 1.0.18 原样封装（实验）

### 5.1 为什么不改 1.0.18 rootfs

1.0.18 原厂 rootfs `bytes_used=0xba51dc`（12,210,652 B），距 12 MiB 槽上限只剩约 372 KB 余量。
用 `mksquashfs 4.6.1` 加 dropbear 重新压缩后为 12,685,312 B > 12,582,912 B，超过槽上限，因此 1.0.18 实验镜像
使用**原样官方 rootfs（逐字节不改）**；登录/SSH 依赖设备现有 1.0.12 overlay，或后续另做 rootfs 优化再打包。

### 5.2 槽封装结果

| 产物 | 目标 | 大小 | MD5 | SHA-256 |
|---|---|---|---|---|
| `op_single_high_1.0.18_0x4800000.bin` | r1 非活跃高槽 | 20,709,376 B | `c8094208375bfacfab286b0dcbc47043` | `e19cea7f6cf98dbc1124f1f8042f97f02efa63547a89a7635e83ae334f3354fa` |
| `op_tphdr_high_1.0.18_0x20000.bin`（r1 `mtd13` 头，仅改 `+0xa0`） | r1 高槽头模板 | 131,072 B | `fae7899e06ec745bcb498aa35e60d74b` | `6fdc2f704faa295fad321df996e6414d265d3388f91d303f3c39647e94e27dc6` |
| `op_single_low_1.0.18_0x800000.bin` | master/r2 非活跃低槽 | 20,709,376 B | `affec9f9d375040340d3fc4b86ee663a` | `554af5dd6b70a1948e9e880c001f5e6ddf0b98320090866410255759436911b9` |
| `op_kernel_1.0.18_0x400000.bin`（FIT `0x285e10` 后补 0xFF） | 通用 | 4,194,304 B | `dcece0022d3821579b30532cf0e756f2` | `cdbbc94bff38b672bb9bf44c08c8cbfbc1217ad4a6fb428db3c4d9d2c61e09d2` |
| `op_rootfs_1.0.18_0xc00000.bin` | 通用 | 12,582,912 B | `cc60341026a0ec3c2765257e74eb834a` | `65da2d73684daa28535edb0f5b8149567de48d090dea211dc1c687aa9d4eed85` |

- 高槽头来自 r1 的 `mtd13`（高槽几何 + `+0x90=6a778510…`）；低槽头来自 master/r2 的 `mtd13`（低槽几何 + `+0x90=6a778510…`）。
- 1.0.18 kernel FIT totalsize `0x285e10`（2.52 MB）；3 个 FDT 与 1.0.12 逐字节相同；rootfs SquashFS `bytes_used=0xba51dc`。
- 旧版高槽镜像（`+0x90=f56b…`，SHA-256 `8e6ca792…`）已作废：r1 切高槽会被一级 u-boot 判 image_2 校验失败并自动回退原低槽。

### 5.3 1.0.18 启动判定

引导链层面可通过（详见 `docs/03-boot-chain.md` §7）；业务层（OEM 不匹配、旧 overlay、NSS/Wi-Fi/Mesh 2.0）
未验证，且校验通过后启动失败不会自动回退。

## 6. 槽镜像构造与校验脚本

仓库 `official-mod/scripts/` 提供研究时用的脚本（路径需按本地环境调整）：

| 脚本 | 作用 |
|---|---|
| `build_slot.py` | 由 1.0.12 kernel + 1.0.12mod rootfs + r1 mtd13 头生成 r1 高槽 1.0.12mod 镜像/分件 |
| `build_slot_1018.py` | 由 1.0.18 kernel FIT + 1.0.18 rootfs + r1 mtd13 头生成 r1 高槽 1.0.18 镜像/分件 |
| `build_low_slot.py` | 由 kernel + rootfs + master/r2 mtd13 头生成低槽镜像（1.0.12mod 与 1.0.18） |

脚本内的不变量（与 `docs/03-boot-chain.md` 一致）：

- 槽头 0x20000 字节来自目标非活跃槽；与模板比较只允许 `+0xa0..+0xaf` 变化（16 字节）；
- kernel 区 0x400000 字节（不足补 0xFF，FIT/填充校验）；
- rootfs 区 0xC00000 字节（不足补 0xFF，SquashFS 校验）；
- 单镜像 `0x13C0000` 字节：`tphdr@0`、`kernel@0x80000`、`rootfs@0x7C0000`；
- `payload_md5 = md5(kernel_region ‖ rootfs_region)` 写入 `+0xa0`；
- `+0x90` 保持模板中的 u-boot md5，不写 u-boot 区。

> 这些脚本在生成时使用研究环境的设备备份（mtd5/mtd6/mtd13 等）作为输入，本仓库不分发这些输入中的逐台唯一数据。
> 需要复现时，请使用自己的设备备份或 `firmware/scv1-1.0.12-baseline/` 的公共基线文件，并从本机 mtd13 头部取模板。

## 7. 无 TTL 方案（已有 root 时从系统内写非活跃槽）

### 7.1 工具

- `mtd`：`official-mod/tools/mtd`，24,589 B，来自 OpenWrt/LEDE 17.01.7 `arm_arm926ej-s` 的 `mtd` 包
  （源 md5 `de89ac1b9e5d07d4f4906f2554ddd9fa` 的 ipk 解出；sha256 `e8b77f421950edc612ad69e4addae15154e2b8e61494f6e8f962634c453660e9`）。
  它是动态链接、依赖原厂 rootfs 的 `libc.so`、`libgcc_s.so.1`、`usr/lib/libubox.so`：
  - 动态符号检查：`libubox.so` 导出 `md5_begin/md5_hash/md5_end/md5sum`；未解析的 6 个 TRX 相关符号
    （`mtd_fixseama/mtd_fixtrx/mtd_fixwrgg/mtd_resetbc/trx_check/trx_fixup`）是弱引用，不影响 erase/write/read；
  - **未在真机上实际执行过该工具**，只做了 ELF/依赖/符号层面的兼容性检查。若真机无法运行，不要改用 `dd` 写 flash。
- `bootflag_01.bin` / `bootflag_02.bin`：128 KiB，前 8 字节分别为 `55 AA 42 46 00 00 00 01/02`，其余 0xFF；
  与原厂 mtd14 备份格式一致（sha256 `9854f0ec…` / `757576cf…`）。
- 工具的 SHA-256 见 `official-mod/tools/SHA256SUMS.txt`；官改成品/分件的校验值见 `docs/07-evidence-index.md` §3.2
  （成品未随仓库分发）。
- 命令语法：`mtd -f -e <device> write <imagefile> <device>`（`-e` 先擦除指定设备，`-f` 跳过 TRX 头检查）。

### 7.2 逐台矩阵（必须以现场实测为准）

| 设备 | 当前 `boot_flag` | 活跃槽 | 非活跃槽 | 写入设备 | 要写入的镜像 | 切槽后 flag |
|---|---|---|---|---|---|---|
| r1 | `01` | 低槽（物理 0x700000/0x800000/0x880000/0xFC0000） | 高槽（0x4700000/0x4800000/0x4880000/0x4FC0000） | `/dev/mtd13` | `op_single_high_*_0x4800000.bin`（r1 头） | `02` |
| master | `02` | 高槽 | 低槽（0x700000/0x800000/0x880000/0xFC0000） | `/dev/mtd13` | `op_single_low_*_0x800000.bin` | `01` |
| r2 | `02` | 高槽 | 低槽 | `/dev/mtd13` | `op_single_low_*_0x800000.bin` | `01` |

- `mtd13` 是 `firmware_bak`（0x2620000 的聚合区），写入镜像长 0x13C0000；其槽头几何决定目标物理槽。
- r1 的非活跃槽在物理高地址；master/r2 的非活跃槽在物理低地址。三台非活跃槽 u-boot 都是 2 月版 6a77。

### 7.3 操作步骤（仅在计划执行时使用；本次未执行）

以 r1 为例（master/r2 换成低槽镜像与 `bootflag_01.bin`）：

```sh
# 0) 在电脑上把文件传到设备 /tmp（tmpfs）：mtd、槽镜像、对应 bootflag 文件
#    传前/后核对 md5 / sha256 与清单一致
# 1) 只读确认当前 boot_flag
head -c 16 /dev/mtd14 | hexdump -C            # 01 → 低槽活跃；02 → 高槽活跃
# 2) 只读确认非活跃槽 mtd13 的槽头几何与 u-boot md5
dd if=/dev/mtd13 bs=1 count=256 2>/dev/null | hexdump -C
#    r1: +0x50 应为 04 80 00 00（高槽 0x4800000），+0x90 应为 6a 77 85 10 5b 00 d3 2e bf 17 4f 09 5e a5 1f 32
#    master/r2: +0x50 应为 00 80 00 00（低槽 0x800000），+0x90 同为 6a 77 …
#    若 +0x90 不是 6a77… 或几何不匹配，停止，不要写
# 3) 确认工具可运行（只读，不写 flash）
chmod +x /tmp/mtd; /tmp/mtd           # 打印 Usage: mtd ... 说明能运行
# 4) 只写非活跃槽聚合区 mtd13（不要写 mtd4/5/6/8/14 之前的任何活跃区）
/tmp/mtd -f -e /dev/mtd13 write /tmp/slot.bin /dev/mtd13
# 5) 回读校验：必须是 slot.bin 的前 0x13C0000 字节 md5
dd if=/dev/mtd13 bs=65536 count=316 2>/dev/null | md5sum
#    316 * 65536 = 0x13C0000
# 6) 校验一致后切换 boot_flag（r1 用 02，master/r2 用 01）
/tmp/mtd -f -e /dev/mtd14 write /tmp/bootflag.bin /dev/mtd14
head -c 16 /dev/mtd14 | hexdump -C           # 确认 55 aa 42 46 00 00 00 01/02
# 7) 重启
sync; reboot
```

注意事项：

1. **严禁 `dd of=/dev/mtd*`**（会绕过 NAND ECC/坏块处理）；禁止 `dd if` 写 flash；禁止整擦 `firmware`/`firmware_bak`
   之外的分区。上面的 `mtd -e /dev/mtd13` 会擦除非活跃聚合区（含其原 1.0.8 槽内容），不会碰活跃槽。
2. 写入过程不要断电。mtd 写失败/回读 md5 不一致时不要切 `boot_flag`，原活跃槽仍完好。
3. **自动回退只发生在“一级校验失败”时**：如果新槽通过一级校验但内核/rootfs 起不来、或启动后网络不可达，
   一级 u-boot 不会自动切回。无 TTL 时这可能造成失联；建议先在读系统内准备一个一次性看门狗脚本（N 分钟未确认
   就写回旧 `boot_flag` 并重启），但它无法挽救内核 panic。也可先只完成第 4–5 步（写非活跃槽并校验），
   在切 `boot_flag` 前接好 TTL。
4. 清空/保留 overlay（mtd7）会影响登录方式与配置；1.0.12mod rootfs 已含 dropbear，1.0.18 原样 rootfs 依赖现有 overlay。
5. 1.0.18 属跨 OEM 实验，不建议作为首次无 TTL 验证对象；首次链路验证建议用 1.0.12mod。

### 7.4 回退

- 新槽能进入系统：在系统内用同一 `mtd` 写回旧 `bootflag`（r1 `01`，master/r2 `02`）并重启即可切回原活跃槽；
- 新槽完全无法启动：原活跃槽数据未被擦除，但需要 TTL/串口在原厂 u-boot 中改 `boot_flag` 或恢复；
- 回滚后核对 `head -c 16 /dev/mtd14 | hexdump -C` 恢复原值（r1 `01`，master/r2 `02`）。

## 8. TTL/串口方式（有 TTL 时更稳）

在 u-boot 命令行（或 kit）中，不通过 Linux 的 mtd 工具：

1. 将槽镜像放到 TFTP，`tftpboot 0x44000000 <slot.bin>` 并核对 md5/长度；
2. 只擦写目标槽范围（以 r1 高槽为例）：`nand erase 0x4800000 0x13c0000`；
   `nand write 0x44000000 0x4800000 0x13c0000`；再 `nand read` 回读 + `crc32` 对比；
   （更保守）不要整擦整个 0x2620000 聚合区，也不要碰 0x4700000 的 u-boot；
3. 切换 `boot_flag`：写 `0x4000000` 的 8 字节或使用原厂一级 u-boot 的 `setflag` 命令（如可用）；
4. 重启验证。

有 TTL 的最大价值：新槽通过校验但启动失败时，可以直接在 u-boot 里改回 `boot_flag`，不需要网络/用户态。

## 9. 验证清单（若将来真机验证）

- 串口/启动日志：一级校验输出、二级 `bootipq` 读取 kernel 的 offset/size、FIT 配置 `config@mp03.1`；
- `/proc/cmdline`、`/proc/mtd`、`dmesg`（模型 `AP-MP03.1`、NSS 驱动加载）；
- `iw dev`：phy#0 2.4G + phy#1 5G；4 LAN + 1 WAN 逐口链接/速率；
- SSH 22（1.0.12mod）/ telnet（1.0.18 视 overlay）；Web `dms`；云/e-Link 行为；
- NSS 模块 `rtl8367sc_gsw`/`qca_nss_dp`/`qca_ssdk`/`qca_nss_drv` 是否加载及统计；重启后配置保留；
- 回滚演练：切回原 `boot_flag` 能回原槽。

## 10. 未完成 / 后续可做

- 未在真机刷入任何官方改镜像；未验证 1.0.12mod / 1.0.18 的实机启动与功能。
- 1.0.18 rootfs 未做瘦身/重打包，无法加入 dropbear；若要让 1.0.18 可独立登录，需要先优化 rootfs 体积。
- 2.0.x：需替换 FIT 的 `fdt@mp03.1` 为适配 DTB（参考 1.0.12 MP03.1 或修 2.0.2 MP02.1 的 GPIO/PHY）并重算 FIT hash；
  本次未构建。
- 阶段 2 的净化/增强（去 e-Link/云、替换 `psh`、限制 telnet、加入 armel 工具等）仅列在旧研究记录中，未实施。
