# WTA301 刷机指南（ImmortalWrt v25.12.2 + NSS 固件）

> 适用：TP-Link WTA301（IPQ5018 + QCN6122 + RTL8367S，256MiB RAM / 128MiB NAND）。
> 本指南基于你的三台电信定制版 1.0.12（已 root、全盘备份齐全）。
> ⚠️ 刷机有风险，**必须先接 TTL 串口兜底**；本指南按「先稳后快」排序。

## 0. 前置检查（三台逐台确认）

每台机器唯一的身份数据是 `mtd1 factory_info`、`mtd2 art`（无线校准），**绝不能跨机混用**：

| 机器 | MAC | 对应的备份目录 | 对应的 BDF |
|---|---|---|---|
| master | 48:5F:08:39:46:4F | `master_10.89.2.253_...` | 尚未单独生成 |
| r1 | 04:F9:F8:7C:B6:6F | `r1_10.89.2.252_...` | ✅ 已由 r1 ART 生成 |
| r2 | 3C:6A:48:87:0C:5D | `r2_10.89.2.251_...` | 尚未单独生成 |

给 master / r2 单独构建时，先各自备份 ART 再生成 BDF：

```bash
python3 scripts/gen-bdf.py --art <该机的 mtd2_art.bin> --outdir board/bdf
```

> 说明：HeRockOne 的 `12-wta301-caldata` hotplug 在运行时从**本机自己的 ART** 提取射频校准
> （`cal-ahb-*.wifi.bin`），`board-2.bin` 只负责板型/variant 匹配。所以用 r1 BDF 构建的包
> 刷到另一台**通常也能起 Wi-Fi**，但为了合规与万无一失，建议每台用自己 ART 生成的 BDF 构建/刷入。

## 1. 刷机路径总览

当前你的机器是**原厂 1.0.12**，Flash 布局为原厂 15 项 RedBoot 分区表（与作者 2.0.2 完全一致，
60 楼分析已核实）：

```
0x0000000  factory_boot  3.75M   一级 u-boot（永不写，TTL 命脉）
0x0400000  factory_info  128K    设备唯一
0x0480000  art           128K    射频校准（逐台唯一）
0x0700000  normal_boot   256K    B 槽(低槽)二级 u-boot
0x0800000  firmware      38.1M   B 槽聚合：TP头@0x800000 + kernel@0x880000 + rootfs@0xfc0000
0x4700000  normal_boot_bak 256K  A 槽(高槽)二级 u-boot
0x4800000  firmware_bak  38.1M   A 槽聚合：TP头@0x4800000 + kernel@0x4880000 + rootfs@0x4fc0000
0x4000000  boot_flag     128K    槽标志（55aa4246 第8字节 01=低槽 02=高槽）
```

**两条刷入路线**（推荐 A）：

> ⚠️ **先破除一个常见误解**：HeRockOne README 里「按住 reset 上电约 40 秒进 u-boot failsafe 网页」
> 是 **ubootkit（他改写的 u-boot + HTTP 恢复页）的功能**，前提是 u-boot 槽里已经是 kit。
> **原厂 u-boot 没有按键进网页**：原厂 Web 恢复只在「双镜像验签全失败」时自动触发，
> 且要求 TP 私有头 + RSA 签名 + HwID 匹配，自编固件传不上去。所以在**原厂系统上网页刷不了**，
> 首次刷入只能走下面的「路线 A（TTL 装 kit）」或「路线 B（免拆 root 写槽）」；装好 kit 之后
> 「reset 40 秒网页恢复」才可用。

### 路线 A（推荐，稳妥）：先用 HeRockOne 的 OpenWrt 完成初始化（一次性），再 sysupgrade 刷本固件

第 1 步是一次性「装不死 uboot + 换分区布局」（HeRockOne 已验证的那套）：

1. **接好 TTL**：3.3V 电平，115200 8N1，GND 共地。确认能在开机时打断一级 u-boot。
2. 按 `HeRockOne/TP-Link-WTA301-OpenWrt` 的 `docs/USER-MANUAL.md` §3：
   - 断电按住 reset → 上电 → 等约 40 秒红灯常亮进入 u-boot failsafe；或 TTL 打断后进 kit；
   - 用他的 `wta301-uboot-p21c.bin`（ubootkit，md5 `d0ada9f76e4f1aba9b96a559a5220cee`）把 A 槽(0x4700000)
     和 B 槽(0x700000) 的 u-boot 换成 kit，并重算槽头 `+0x90` md5（**这一步直接用他的工具，别手算**）；
   - 网页恢复页上传他的 25.12.6 网页包（`wta301-op-25.12.6-Pxx.bin`），或 TTL 下 `nand write`；
   - 确认能进 OpenWrt 的 LuCI（192.168.1.1）。
3. 在他那版 OpenWrt 里确认分区已加宽：
   ```sh
   cat /sys/class/mtd/mtd5/size     # 应为 7602176 = 0x740000
   ```
4. **系统内刷本固件**（推荐，配置和 overlay 自动保留）：
   ```sh
   sysupgrade -n /tmp/wta301-immortalwrt-nss-sysupgrade.bin
   ```
   或 LuCI → 系统 → 备份/刷写固件 → 上传 `*-sysupgrade.bin`。
   重启后进 LuCI，确认 NSS：
   ```sh
   dmesg | grep -i nss
   cat /sys/kernel/debug/qca-nss-drv/stats/ipv4
   ```

### 路线 B（免拆机、免 TTL）：原厂 root 下系统内写 Flash

**不需要拆机接 TTL**——你已经有 root（getroot 那套），可以在原厂 Linux 里直接写 Flash。
原厂 **Web 界面刷不了**（dms / 一级 u-boot Web failsafe 都要 TP 私有头 + RSA 签名 + HwID，
自编包传不进去），所以免拆的正道是「系统内 mtd 写非活跃槽」。

#### 原理与护栏

- 一级 u-boot 有**双向自动回退**（`Image_1 check failed, to check image_2 now`）：
  只要**只写非当前启动槽**，写坏了也不怕——重启后一级 u-boot 验新槽失败会自动跳回原厂旧槽，
  照样免 TTL 恢复。**唯一真砖风险是把两个槽都写坏，或改坏 `boot_flag`/一级 u-boot。**
- 原厂**没有** `mtd` / `nandwrite` / `flash_erase`，需要交叉编译静态 `mtd` 上传。
- **绝不能 `dd of=/dev/mtdN`**（绕过 NAND ECC 会把分区写废）；必须 `mtd erase` + `mtd write`。
- 槽头 `0x800000`(低槽) / `0x4800000`(高槽) 的 `+0x90`/`+0xa0` md5 要重算；`boot_flag` 最后改。
- 只写**非当前启动槽**：先看 `boot_flag` 第 8 字节（`01`=低槽活跃→只能写高槽 A；
  `02`=高槽活跃→只能写低槽 B）。你的三台：master/r2=`02`、r1=`01`，逐台复核！

#### 步骤（以 r1，flag=01（低槽 B 活跃）为例；目标 = 把 A 槽（高槽）换成新系统）

1. **交叉编译静态 mtd 工具**（本机 armv7l，musl 静态最稳）：
   ```bash
   # 例：用 OpenWrt SDK/toolchain 交叉编译 mtd-utils 的 mtd（或直接编 mtd-utils 全套）
   # 传到板子：/tmp/mtd（原厂 /tmp 是 tmpfs，重启即失，正合适）
   ```
   若用 mtd-utils 的 `mtd`：`mtd erase <label>` 擦整个分区、`mtd write <file> <label>` 写。
   （BusyBox 的 mtd 不认 `-e`；只用 erase + write 两条命令。）
2. **准备 A 槽内容**（全部在 PC 上离线算好、校验 md5）：
   - 新槽头（0x20000）：基于原 A 槽头（备份 `mtd13_firmware_bak.bin` 的前 0x20000）修改：
     - `+0x5c` KERNEL_LEN、`+0x60` ROOTFS_LEN = 新镜像实际长度；
     - `+0x90` = 新 u-boot 槽镜像（ubootkit）的 md5；
     - `+0xa0`/`+0xb0` = `md5(kernel 区按长度补 0xFF ‖ rootfs 校验区)` 的两半；
     - `+0x48..+0x64` 几何字段保持 A 槽物理地址不变。
   - 新 u-boot 槽镜像（ubootkit，`wta301-uboot-p21c.bin`，256K → 写进 `normal_boot_bak`）
   - 新内核（≤ 0x740000）与 rootfs（≤ 0xc00000）——从构建产物里按 HeRockOne 的打包格式拆出，
     并**逐段回读 md5 校验**。
3. **写入 A 槽（非活跃槽）**：
   ```sh
   /tmp/mtd erase normal_boot_bak && /tmp/mtd write ubootkit.bin normal_boot_bak
   /tmp/mtd erase kernel_bak      && /tmp/mtd write kernel.bin     kernel_bak
   /tmp/mtd erase rootfs_bak      && /tmp/mtd write rootfs.bin     rootfs_bak
   # 槽头：擦 firmware_bak 的第 0 个 128K 块再写 0x20000（不要 erase 整个 38M 聚合分区！）
   # 用 mtd-utils 的 flash_erase /dev/mtd13 0 1 + nandwrite -p /dev/mtd13 tphdr.bin
   ```
   之后全部**回读 md5 校验**（`dd if=/dev/mtd9 ... | md5sum` 等）。
4. **最后切槽**（可逆开关）：
   ```sh
   # boot_flag 镜像 = 55 AA 42 46 00 00 00 02 + 0xFF 填满 0x20000
   /tmp/mtd erase boot_flag && /tmp/mtd write bootflag_A.bin boot_flag
   ```
5. **重启** → 一级 u-boot 验 A 槽 → 跳 kit → kit 引导新系统。失败时一级 u-boot 自动回退 B 槽原厂。
6. 进新系统后（此后的升级全部免拆：LuCI sysupgrade 或网页恢复页）：确认 NSS 与整机状态
   （见第 2 节验收清单）。

> ⚠️ 切记：**不要对活跃槽动手**、不要写 `factory_boot`(mtd0)、不要把槽头 md5 算错、
> 不要在写入中途断电。有完整 17 分区备份 + 一级 u-boot 自动回退兜底，但操作要仔细。
> 若心里没底：TTL 串口是「后悔药」，接上更安心；不接也能走完上述流程。

## 2. 刷后验证清单（逐项打钩）

```sh
# 系统
cat /etc/openwrt_release
# NSS 核心
dmesg | grep -iE 'nss|ecm'
lsmod | grep -E 'qca_nss|qca_dwmac|rtl8365' 
# NSS 固件与统计
ls -l /lib/firmware/qca-nss0-retail.bin
cat /sys/kernel/debug/qca-nss-drv/stats/ipv4 | head
# 有线口 / 交换机
ip link; swconfig list 2>/dev/null; dmesg | grep -i rtl8365
# 双频 Wi-Fi
iw dev
# 内存（256MB 板关键）
free -m
cat /proc/meminfo | grep -E 'MemTotal|MemAvailable'
```

性能验收（NAT 转发时 CPU 占用应明显低于原厂软件转发）：

```sh
# 在 LAN 侧设备跑 iperf3，同时板子上观察 CPU
top -b -n 2 | tail -3
```

## 3. 回滚（回原厂）

- **B 槽低地址 `kernel_bak@0x0880000` + `rootfs_bak@0x0fc0000`**（原厂 1.0.12）完好保留，
  `tphdr` 在 `mtd8`/`mtd13` 起点；恢复可用 TTL 下 `nand write` 回 A/B 槽原厂镜像，或
  在 OpenWrt 里 `mtd write` 到**非当前槽**并改 `boot_flag`。
- 每台机器的完整备份（17 个 mtd + MANIFEST.md5）在 OpenList `/WTA301-backup/`。
- 三台 `boot_flag` 当前值：master/r2 = `02`（A/高槽），r1 = `01`（B/低槽）——动手前务必复核。

## 4. 已知限制（刷前心里有数）

- **内存紧**：256MB 板 `MemTotal` 约 174MB，ath11k 吃 ~73MB，空闲仅 ~40MB；`nss_region` 固定 8MiB；
  不要往 overlay 塞大包（可用空间 ~28MB）。
- **5GHz 满载温度高**（~90°C），建议加散热片。
- **无独立 WAN 口**：5 个口都在 `br-lan`（原厂设计），wan 口逻辑用交换端口或 VLAN 实现。
- **NSS 依赖闭源固件 blob**（`qca-nss0-retail.bin`，12.2/12.5）与 out-of-tree 补丁，上游化无望；
  升级内核/软件包前先看本工程 `BUILD-LOG.md` 的补丁清单。
- **CPU 口 SGMII 1Gbps**：NSS 收益是把 CPU 从 ~80% 压到个位数、不是突破千兆。

## 5. 故障速查

| 症状 | 可能原因 | 处理 |
|---|---|---|
| 刷完变砖无输出 | u-boot 槽写坏 | TTL 进一级 u-boot，从 `factory_boot`/原厂 B 槽恢复 |
| 开机卡在 u-boot | 槽头 md5 没重算 | TTL 下 `nand read` 槽头重签或切槽 |
| 有线口不通 | 交换机驱动/SerDes | 核对 `rtl8365mb` 与 SGMII 1G 配置；`ethtool eth0` |
| 无 Wi-Fi | caldata/BDF 不匹配 | 核对本机 ART 与 `board-2.bin`；`dmesg | grep ath11k` |
| NSS 未启用 | 驱动没起/固件缺失 | `lsmod`、`dmesg | grep nss`、`/sys/kernel/debug/qca-nss-drv/` |
| 重启后配置丢失 | overlay 卷名问题 | 确认 `rootfs_data3` 卷 `wta301data` 挂载 |
