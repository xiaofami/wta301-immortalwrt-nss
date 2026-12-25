# 04 官方固件基础修改（官改）研究

记录在三台 `WTA301scv1`（原厂 1.0.12）上做“官方固件基础修改（官改）”的路线、离线构建、槽镜像构造、
无 TTL / TTL 方案与风险。**全部为离线研究与文件准备，没有把任何官改/自编镜像写入实机**。

## 1. 路线与边界

原厂 4.4.60 + QSDK 已带完整可用的 NSS 栈：`qca-nss-drv`、`qca-nss-ecm`、`qca-nss-dp`、`qca-ssdk`、
`rtl8367sc_gsw`（RTL8367S family C）与 `qca-nss0-retail.bin`；2.4G/5G 驱动、校准与 Mesh 组件都在。
ImmortalWrt 6.12 回移版缺 Wi-Fi/交换口 NSS offload（见 [`06-immortalwrt-postmortem.md`](06-immortalwrt-postmortem.md)），
所以改走官改：**保留原厂内核 FIT、DTB、两级 u-boot、NSS/ECM/交换驱动与所有固件 blob，只改 SquashFS rootfs**。
无法借此更换内核或加入需要内核模块的功能。

## 2. 原厂系统约束

约束（逐条列出，更宽的文字放列表里）：

- **用户态 ABI**：32 位 ARM EABI5 soft-float（armel）、musl 1.1.16、busybox 1.19.4。不可用 armhf/aarch64 包；
  LEDE 17.01.7 armel 或静态程序可用。
- **init/配置**：`/etc/rc.common` + `/etc/rc.d/S*`，无 procd/uci；init 不能依赖 procd/uci，不要跑 OpenWrt ipk postinst。
- **内核模块**：4.4.60 厂商内核，约 34 个 `.ko`；NSS/交换/无线配套。不改 kernel/DTB/模块；改 rootfs 不影响原厂 NSS。
- **rootfs 格式**：SquashFS 4.0 / xz / 256 KiB block，槽上限 12 MiB；须保持兼容参数并 ≤ `0xC00000`。
- **槽头校验**：一级校验几何 + `+0x90`（u-boot md5）+ `+0xa0`（payload md5），槽级无 RSA；
  不换 u-boot 只改 `+0xa0`，`+0x90` 用目标槽自己的值。
- **启动选槽**：`boot_flag` 第 8 字节 01 低槽 / 02 高槽；校验失败自动回退另一槽。写非活跃槽再切 flag，保留活跃槽。
- **官方 Web 升级**：RSA-1024 + productId/PN/HwID 校验；自编/官改包不能走官方 Web，只能 mtd 或 TTL。
- **overlay**：rootfs `mtdblock6`；overlay mtd7（`ubi.mtd=7`）、config mtd3；rootfs 改后无需改 cmdline，
  清/留 overlay 会影响登录与配置。

## 3. 基线：三台共同的 1.0.12 scv1

```text
kernel  mtd5_kernel.bin    4 MiB   md5 a81120599dc96e4107f0070ee8835207  FIT totalsize 0x27a034
rootfs  mtd6_rootfs.bin   12 MiB   md5 2c36e5412ed799d9517bdd7c099c0645  SquashFS used 0xaadfda, 1390 inodes
u-boot  活跃槽/非活跃槽两种（f56b… / 6a77…）；NSS 固件 qca-nss0-retail.bin md5 1010192e…
```

选择 1.0.12 作基线：三台运行中、与硬件/ART/驱动完全配套；1.0.18 属 `WTA301v1` 另一 OEM 分支且构建更早，只作第二阶段实验。

## 4. 阶段 1：1.0.12 官改验证版（1.0.12mod）

目的：验证“修改 rootfs → 重打包 → 重算槽头 → 写非活跃槽 → 切 `boot_flag`”全链路，尽量不影响原厂功能。

### 4.1 改动清单

改动清单（全部在 rootfs 内）：

- **dropbear**：`/usr/sbin/dropbear`（151,919 B），LEDE 17.01.7 `arm_arm926ej-s` 的 2017.75-5（musl 1.1.16）；
  命令链接 `/usr/bin/{ssh,scp,dbclient,dropbearkey} -> ../sbin/dropbear`。
- **启动脚本**：`/etc/init.d/dropbear` 与 `/etc/rc.d/S51dropbear`；不依赖 procd/uci，`dropbear -R -p 22`，首启生成 host key。
- **正常 shell**：`/etc/profile` 去掉末行 `/sbin/psh`，登录后为普通 ash。
- **root 口令**：`/etc/shadow` root 字段改为原持久化方案测试口令（**公开文档不列口令/哈希**）；真机使用后应改密。
- **标记**：`/etc/wta301-mod-release` 记录基线 md5 与改动摘要。

init 脚本内容（已写入 rootfs）：

```sh
#!/bin/sh /etc/rc.common
START=50
STOP=50

start() {
	mkdir -p /etc/dropbear /var/run
	/usr/sbin/dropbear -R -p 22
}

stop() {
	killall dropbear 2>/dev/null
}
```

依赖检查：dropbear 2017.75-5 只依赖原厂 `libc.so` / `libgcc_s.so.1`；未解析动态符号为 0（离线 `objdump -T` 检查）。
`/etc/dropbear` 初始为空目录，host key 在首次启动时生成并写入 overlay。

### 4.2 重打包与产物

rootfs 解包/重打包要点：

```bash
# 从 mtd6_rootfs.bin 解出（SquashFS 4.0 / xz / 256K）
unsquashfs -d rootfs_stock mtd6_rootfs.bin
# 修改后重新打包；实测命令参数保持 xz + 256K block
mksquashfs rootfs_mod rootfs_mod.squashfs -comp xz -b 262144 -noappend
# 结果 11,608,064 B < 0xC00000（余 974,848 B）
```

| 产物 | 大小 | 用途 |
|---|---|---|
| `rootfs_mod.squashfs` | 11,608,064 B | 1.0.12mod 根文件系统（used `0xb11c74`） |
| `op_rootfs_1.0.12mod_0xc00000.bin` | 12,582,912 B | 尾部 0xFF 补齐 |
| `op_kernel_1.0.12_0x400000.bin` | 4,194,304 B | 原厂 1.0.12 FIT 未改 |
| `op_single_high_1.0.12mod_0x4800000.bin` | 20,709,376 B | r1 高槽（头取自 r1 mtd13，+0x90=6a77…） |
| `op_single_low_1.0.12mod_0x800000.bin` | 20,709,376 B | master/r2 低槽（头取自 master/r2 mtd13） |

校验值：

```text
rootfs_mod.squashfs
  md5    2a3f0e843fb3348cbe15da04b51f270b
  sha256 c5e13dac7f66af4fff5e0c376be66cc2248a7770c00bc8371d8aad2651565ff8
op_rootfs_1.0.12mod_0xc00000.bin
  md5    8ceba08060843a633a88795632e3162f
  sha256 6212bb3af700ed54a9b10392e85459c2e0636a352f426407979d053c97557f09
op_single_high_1.0.12mod_0x4800000.bin
  md5    9c549b617724fce7c09ed8ad3bb129ff
  sha256 a717e0115117f95a836bbfddc8829c6908f95eb3b8e96599465ba5f6fc870f12
op_single_low_1.0.12mod_0x800000.bin
  md5    beda4945a946c12b97ce37c6d39d6491
  sha256 a680539df376b9f0c43c0edaf236dc7211ac95ec289d9c4b5f353057840ca179
```

- 两个单镜像与目标槽头模板逐字节比较：仅 `0xa0..0xaf` 16 字节不同。
- 旧版高槽镜像（用 master 活跃高槽头 `f56b…`）sha256 `c3236571…` 已作废。
- 成品镜像含测试口令哈希，不随公开仓库分发；哈希留在私有存储供核对。

## 5. 阶段 2：1.0.18 原样封装（实验）

1.0.18 原厂 rootfs `bytes_used=0xba51dc`（12,210,652 B），距 12 MiB 槽上限只有 372 KB；
用 mksquashfs 4.6.1 加 dropbear 重压缩为 12,685,312 B，超出槽上限 102,400 B。因此改为**原样官方 rootfs（不改内容）**，
交叉点：用 1.0.18 原样 kernel + rootfs 拼槽，保留目标槽 u-boot，测试能否启动；SSH 依赖现有 1.0.12 overlay。

| 产物 | 目标 | 大小 |
|---|---|---|
| `op_single_high_1.0.18_0x4800000.bin` | r1 非活跃高槽 | 20,709,376 B |
| `op_tphdr_high_1.0.18_0x20000.bin` | r1 高槽头（只改 +0xa0） | 131,072 B |
| `op_single_low_1.0.18_0x800000.bin` | master/r2 非活跃低槽 | 20,709,376 B |
| `op_kernel_1.0.18_0x400000.bin` | 通用 | 4,194,304 B |
| `op_rootfs_1.0.18_0xc00000.bin` | 通用 | 12,582,912 B |

校验值（MD5 + SHA-256）：

```text
op_single_high_1.0.18_0x4800000.bin
  md5 c8094208375bfacfab286b0dcbc47043
  sha256 e19cea7f6cf98dbc1124f1f8042f97f02efa63547a89a7635e83ae334f3354fa
op_tphdr_high_1.0.18_0x20000.bin
  md5 fae7899e06ec745bcb498aa35e60d74b
  sha256 6fdc2f704faa295fad321df996e6414d265d3388f91d303f3c39647e94e27dc6
op_single_low_1.0.18_0x800000.bin
  md5 affec9f9d375040340d3fc4b86ee663a
  sha256 554af5dd6b70a1948e9e880c001f5e6ddf0b98320090866410255759436911b9
op_kernel_1.0.18_0x400000.bin
  md5 dcece0022d3821579b30532cf0e756f2
  sha256 cdbbc94bff38b672bb9bf44c08c8cbfbc1217ad4a6fb428db3c4d9d2c61e09d2
op_rootfs_1.0.18_0xc00000.bin
  md5 cc60341026a0ec3c2765257e74eb834a
  sha256 65da2d73684daa28535edb0f5b8149567de48d090dea211dc1c687aa9d4eed85
```

- 高槽头来自 r1 的 `mtd13`（高槽几何 + `+0x90=6a778510…`）；低槽头来自 master/r2 的 `mtd13`（低槽几何 + 同 md5）。
- 1.0.18 FIT totalsize `0x285e10`，3 个 FDT 与 1.0.12 逐字节相同；rootfs used `0xba51dc`。
- 旧高槽镜像（`+0x90=f56b…`，sha256 `8e6ca792…`）已作废：r1 切高槽时会被一级校验判 image_2 失败并自动回退原低槽。

### 5.1 1.0.18 启动判定与剩余风险

引导链层面可通过（详见 [`03-boot-chain.md`](03-boot-chain.md) §7）；业务层（OEM 不匹配、旧 overlay、NSS/Wi-Fi/Mesh 2.0）
未验证；校验通过后启动失败不会自动回退。

## 6. 槽镜像构造算法

```text
单槽镜像 = tphdr(0x20000)
         + 0xFF 填充到 0x80000
         + kernel(0x400000；FIT 后补 0xFF)
         + 0xFF 填充到 0x7C0000
         + rootfs(0xC00000；SquashFS 后补 0xFF)
总长 = 0x13C0000（20,709,376 B）

tphdr  = 目标设备非活跃槽 /dev/mtd13 的原始 0x20000，仅改：
  +0xa0..+0xaf = md5( kernel_region || rootfs_region )
  +0x90 保持原值（目标槽 u-boot md5；三台非活跃槽均为 6a778510…）
```

低/高槽头几何：

```text
低槽：+0x48=0x700000 +0x4c=0x40000 +0x50=0x800000 +0x54=0x20000
      +0x58=0x880000 +0x5c=0x400000 +0x60=0xFC0000 +0x64=0xC00000
高槽：+0x48=0x4700000 +0x4c=0x40000 +0x50=0x4800000 +0x54=0x20000
      +0x58=0x4880000 +0x5c=0x400000 +0x60=0x4FC0000 +0x64=0xC00000
```

仓库 `official-mod/scripts/` 保留研究时的三个构建脚本（路径需按本地环境调整）：

| 脚本 | 作用 |
|---|---|
| `build_slot.py` | 1.0.12 kernel + 1.0.12mod rootfs + r1 mtd13 头 → r1 高槽镜像/分件 |
| `build_slot_1018.py` | 1.0.18 FIT + 1.0.18 rootfs + r1 mtd13 头 → r1 高槽镜像/分件 |
| `build_low_slot.py` | kernel + rootfs + master/r2 mtd13 头 → 低槽镜像（1.0.12mod 与 1.0.18） |

脚本在生成时读取研究环境设备备份作为输入（未随仓库分发）；不变量：头只允许 `+0xa0..+0xaf` 变化、
payload md5 重算一致、FIT/SquashFS 长度合法。可用 `tools/verify_slot_image.py` 独立校验。

## 7. 无 TTL 方案（已 root，从系统内写非活跃槽）

### 7.1 工具与依赖

- `official-mod/tools/mtd`：24,589 B，OpenWrt/LEDE 17.01.7 `arm_arm926ej-s` mtd；
  sha256 `e8b77f421950edc612ad69e4addae15154e2b8e61494f6e8f962634c453660e9`。
- 依赖原厂 `libc.so`、`libgcc_s.so.1`、`usr/lib/libubox.so`（导出 `md5_begin/md5_hash/md5_end/md5sum`）。
- 6 个未解析 TRX 辅助符号 `mtd_fixseama/mtd_fixtrx/mtd_fixwrgg/mtd_resetbc/trx_check/trx_fixup`
  是弱引用，不影响 erase/write/read。
- **未在设备上运行过该 mtd**，仅做 ELF/依赖/符号检查；若无法运行不要改用 `dd` 写 flash。
- `bootflag_01.bin` / `_02.bin`：各 128 KiB，前 8 字节 `55 AA 42 46 00 00 00 01/02` + 0xFF；
  sha256 `9854f0ec…` / `757576cf…`。

命令形式：`mtd -f -e <device> write <imagefile> <device>`（`-e` 先擦除设备，`-f` 跳过 TRX 检查）。

### 7.2 逐台对照

| 设备 | flag（当前→切后） | 写入设备 | 目标镜像 |
|---|---|---|---|
| r1 | `01` → `02` | `/dev/mtd13` | `op_single_high_*_0x4800000.bin` |
| master / r2 | `02` → `01` | `/dev/mtd13` | `op_single_low_*_0x800000.bin` |

- 三台非活跃槽 u-boot md5 都是 `6a778510…`；但 r1 的非活跃槽是在物理高槽、master/r2 在低槽，几何不同。
- `mtd13` 是 `firmware_bak` 聚合区（`0x2620000`）；写 `mtd13` 会把它整块擦除（旧 1.0.8 槽内容被覆盖），
  然后写入 0x13C0000 的槽镜像，不碰活跃槽。
- `/dev/mtd13` 的路径可用 `firmware_bak` 标签替代（mtd 工具的 `/proc/mtd` 匹配机制支持），以现场 `cat /proc/mtd` 为准。

### 7.3 操作步骤（仅在计划执行时使用；本次未执行）

以 r1 为例（master/r2 换成低槽镜像和 `bootflag_01.bin`）：

```sh
# 0) 电脑把 mtd、槽镜像、bootflag 传到设备 /tmp 并核对校验值
# 1) 只读确认当前 flag
head -c 16 /dev/mtd14 | hexdump -C
# 2) 只读确认非活跃槽头几何和 +0x90
dd if=/dev/mtd13 bs=1 count=256 2>/dev/null | hexdump -C
#    r1: +0x50 = 04 80 00 00；master/r2: +0x50 = 00 80 00 00
#    三台 +0x90 = 6a 77 85 10 5b 00 d3 2e bf 17 4f 09 5e a5 1f 32
#    不匹配就停止
# 3) 确认工具能运行（只读）
chmod +x /tmp/mtd; /tmp/mtd
# 4) 只写非活跃槽
/tmp/mtd -f -e /dev/mtd13 write /tmp/slot.bin /dev/mtd13
# 5) 回读校验（316 × 65536 = 0x13C0000）
dd if=/dev/mtd13 bs=65536 count=316 2>/dev/null | md5sum
#    必须等于镜像前 0x13C0000 的 md5；不一致禁止继续
# 6) 写 boot_flag（r1=02；master/r2=01）
/tmp/mtd -f -e /dev/mtd14 write /tmp/bootflag.bin /dev/mtd14
head -c 16 /dev/mtd14 | hexdump -C
# 7) 重启
sync; reboot
```

### 7.4 回退与边界

- 一级校验失败（头/uboot md5/payload md5 不匹配）且原槽完好：自动回退原槽并改写 flag。
- 校验通过后启动失败：不自动回退；无 TTL 时需在旧槽 overlay 预置一次性看门狗（N 分钟未确认则写回旧 flag 重启），
  但内核 panic 时用户态不执行。最稳妥仍是切 flag 前接好 TTL。
- 新槽能进系统但功能异常：系统内用 mtd 写回旧 flag 并重启。
- 禁止 `dd of=/dev/mtd*`；写入期间不断电；`dd if=` 读是安全的。

## 8. TTL / 串口方式

1. 镜像放 TFTP：`tftpboot 0x44000000 slot.bin` 并核对 md5/长度；
2. 只写目标槽范围（r1 高槽）：`nand erase 0x4800000 0x13c0000`；
   `nand write 0x44000000 0x4800000 0x13c0000`；`nand read` 回读 + `crc32` 对比；
3. 不要整擦 0x2620000 聚合区，也不要写 0x4700000 的 u-boot；
4. 改 `boot_flag`（写 0x4000000 前 8 字节或原厂 `setflag`）；
5. 重启验证。有 TTL 时若新槽通过校验后启动失败，可在 u-boot 直接改回 flag。

## 9. 风险矩阵

| 风险 | 影响 | 缓解 |
|---|---|---|
| 槽头模板取错（活跃槽头/别台头） | 一级校验失败自动回退；不会进目标系统 | 用目标设备 `mtd13` 头；`verify_slot_image.py` 预检 + 设备只读核对 |
| `+0xa0` 算错 / 漏补 0xFF | 一级校验失败回退原槽 | 用脚本计算并回读；检查 payload md5 |
| 写了活跃槽 / mtd13 之外 | 可能破坏当前系统或丢配置 | 只写 `/dev/mtd13`（非活跃聚合区）；按表逐台确认 |
| 校验通过后内核/rootfs 不启动 | 无法自动回退，可能失联 | 先 1.0.12mod，接 TTL 或预置看门狗；保留原槽 |
| 1.0.18 OEM/overlay 不兼容 | 启动后功能异常/无网络 | 仅作实验；先备份 overlay；保留回退手段 |
| mtd 工具不能运行 | 无法刷写 | 不要换 `dd`；改用 TTL；需真机先验证工具 |
| 断电/坏块 | 写入失败/损坏 | 稳定供电；写后回读 md5 一致再切 flag |

## 10. 验证清单

- 启动：一级校验日志、二级读取 kernel offset/size、FIT 配置 `config@mp03.1`；
- 系统：`/proc/cmdline`、`/proc/mtd`、`dmesg`、`iw dev`（2.4G+5G 两路）、`/sys/class/net`；
- 功能：4 LAN+1 WAN 逐口、Wi-Fi、Web dms、SSH 22（1.0.12mod）、Mesh/云、NSS 模块加载与统计、重启保留配置；
- 回滚演练：切回旧 flag 能回原槽。

## 11. 未完成

- 未在真机刷入任何官改镜像；未验证 1.0.12mod / 1.0.18 实机启动与功能。
- 1.0.18 rootfs 未瘦身/重打包（无 dropbear）。
- 2.0.x 适配（替换 `fdt@mp03.1` + 重算 FIT hash）未做。
- 阶段 2 的净化/增强（去 e-Link/云、替换 psh、限制 telnet、加入 armel 工具）未实施。
